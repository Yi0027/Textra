//
//  CoreTestsRunner.swift
//  TextraTests
//
//  Standalone Swift unit test suite verifying Textra's Core Markdown AST, Parser,
//  Serializer, Extended Syntax toggles, VaultLinkIndex, and VaultManager operations.
//

import Foundation

@MainActor private var failures: [String] = []

@MainActor private func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    if !condition() {
        failures.append("FAIL [line \(line)]: \(message)")
    }
}

@main
@MainActor
struct CoreTestsRunner {
    static func main() {
        testCommonMarkAndGFM()
        testYAMLFrontmatterAndRoundTrip()
        testDetailsBlocks()
        testExtendedSyntaxEnabledAndDisabled()
        testWikilinksBacklinksAndSearch()
        testVaultRenamePropagatesWikilinksAndIgnoresObsidian()
        testFootnotesParsingAndRoundTrip()
        testSQLiteFTS5AndOmnisearchOperators()
        testNestedTagTree()
        testKnowledgeGraphGlobalLocalAndPhysics()
        testFileRecoverySnapshotsDiffAndRestore()
        testVaultWideFindAndReplace()
        testJSONCanvasRoundTripAndSpecCompliance()
        testLaTeXMathParserAndMarkdownIntegration()
        testMermaidParserAllDiagramTypes()
        testFreehandSketchCodecAndVaultRecognition()
        testVaultCreateCanvasAndSketch()
        testDataviewInlineFieldsAndQueries()
        testTasksParserRecurrenceAndQueries()
        testPeriodicNotesPathsAndCalendarActivity()
        testTemplaterExpressionsPromptsCursorAndFolderRules()
        testKanbanParsingCardMoveAndSerialization()
        testOutlinerHierarchyIndentAndZoom()
        testAdvancedTablesFormulaEvaluator()
        testSpacedRepetitionSM2SchedulingAndExtraction()
        testFolderNotesAndIconizeSettings()
        testCursorScopedOutlinerAndTables()
        testPlainTextEscapeRoundTripForSimplifiedMode()
        testVaultAssetResolutionAndImageEmbedParsing()
        testTutorialVaultBuilder()
        testNestedListsParseAndSerializeRoundTrip()
        testMarkdownLinterRulesAndPreservation()
        testWebClipperPureAndTextraEnhancedModes()
        testSemanticRelatedEngineHybridAndVectorStorage()
        testFlashcardsClozeAndImageOcclusionExtraction()
        testBlockIDParsingAndBidirectionalPatching()
        testVaultVisibilityRulesAndHiding()
        testDetailsAndHTMLTagsPluginGating()
        testAIRecoverySnapshotsAndOriginTagging()
        testMCPHTTPCodecAndSecurityHeaders()
        testMCPPathGuardAndVisibilityEnforcement()
        testMCPProtocolToolsAndPermissions()
        testMCPExtendedToolsKanbanPropertiesRecoveryAndPrompts()
        testMCPBridgeV2Tools()
        testNoteEncryptionEngineAndPrivacyBoundaries()
        testMCPGranularPathScopesAndEncryptedNotePolicies()
        testVaultExternalChangeEvaluatorAndConflictPaths()
        testNoteHTMLExporterMathMLMermaidAndPrintOptions()
        testTextraURLRouterParsingAndSecurityGuards()
        testSpotlightDescriptorPrivacyAndIdentifiers()
        testVoiceAssetClassificationAndMarkdownFormatting()
        testQuickViewerSupportAndImporter()
        testCrossPlatformIOSSupport()
        testDetailsFormattingAnchorsAndClippedPathResolution()
        testHTMLDocumentParserAndCSS()
        testExtendedHTMLMarkdownParsingAndRoundTrip()
        testHTMLMarkdownConverterBidirectional()
        testHTMLCrossPluginIntegration()
        testMermaidFlowchartLineBreaksAndGanttLabels()
        testTableFormulaArithmeticAndDependencies()
        testStartupCrashAndPerfGuards()
        testFlashcardsRichParsingAndMermaidBranching()
        testWatchComposerAndSyncEngine()
        testLocalizableCatalogIntegrity()

        if failures.isEmpty {
            print("ALL TEXTRA CORE TESTS PASSED (64 suites)")
        } else {
            for failure in failures {
                print(failure)
            }
            exit(1)
        }
    }

    static func testCommonMarkAndGFM() {
        let md = """
        # Main Title

        Paragraph with **bold**, *italic*, ~~strike~~, and `code`.

        > [!tip]+ Helpful Tip
        > Callout body line.

        - [ ] First task
        - [x] Done task

        | Name | Score |
        | :--- | ---: |
        | Alpha | 10 |
        """
        let doc = MarkdownParser.parse(md, syntax: .allEnabled)
        check(doc.headings.count == 1, "Expected 1 heading")
        check(doc.headings.first?.title == "Main Title", "Heading title mismatch")

        let hasCallout = doc.blocks.contains { block in
            if case .callout(_, let type, let title, let foldable, let collapsed, _, _) = block {
                return type == "tip" && title == "Helpful Tip" && foldable && !collapsed
            }
            return false
        }
        check(hasCallout, "Expected foldable tip callout")

        let hasTable = doc.blocks.contains { block in
            if case .table(_, let headers, let alignments, let rows, _) = block {
                return headers.count == 2 && alignments == [.left, .right] && rows.count == 1
            }
            return false
        }
        check(hasTable, "Expected parsed GFM table")

        let toggled = MarkdownSerializer.togglingTask(atLine: 8, in: md)
        check(toggled.contains("- [x] First task"), "Task toggle failed")
    }

    static func testYAMLFrontmatterAndRoundTrip() {
        let md = """
        ---
        tags: [swift, notes]
        aliases: [Home, Index]
        status: active
        ---

        # Hello

        Body text.
        """
        let doc = MarkdownParser.parse(md, syntax: .allEnabled)
        check(doc.frontmatter.count == 3, "Expected 3 YAML properties")
        check(doc.aliases == ["Home", "Index"], "Expected parsed aliases")
        check(doc.tags.contains("swift") && doc.tags.contains("notes"), "Expected frontmatter tags")

        let serialized = MarkdownSerializer.serialize(doc)
        let reparsed = MarkdownParser.parse(serialized, syntax: .allEnabled)
        check(reparsed.frontmatter.count == 3, "Round-trip frontmatter count mismatch")
        check(reparsed.headings.first?.title == "Hello", "Round-trip heading mismatch")
    }

    static func testDetailsBlocks() {
        let md = """
        <details open>
        <summary>Release Notes</summary>

        - Fast native parser

        </details>
        """
        let doc = MarkdownParser.parse(md, syntax: .allEnabled)
        guard let first = doc.blocks.first,
              case .details(_, let summary, let isOpen, let inner, _) = first else {
            check(false, "Expected details block")
            return
        }
        check(summary == "Release Notes", "Details summary mismatch")
        check(isOpen == true, "Expected details open=true")
        check(inner.count == 1, "Expected 1 nested block inside details")

        let serialized = MarkdownSerializer.serialize(doc)
        check(serialized.contains("<details open>"), "Serialized details missing open attribute")
        check(serialized.contains("<summary>Release Notes</summary>"), "Serialized details missing summary")
    }

    static func testExtendedSyntaxEnabledAndDisabled() {
        let md = """
        Highlight ==green:pass==, H^2^O, CO~2~, <kbd>Cmd+K</kbd>, [badge:blue:Beta].

        [progress: Build | 75%]

        :::columns
        Left
        ---
        Right
        :::

        :::tabs
        :::tab First
        One
        :::tab Second
        Two
        :::
        """

        let enabledDoc = MarkdownParser.parse(md, syntax: .allEnabled)
        check(enabledDoc.blocks.contains { if case .progressBar(_, let label, let pct, _) = $0 { return label == "Build" && pct == 75 } else { return false } }, "Expected progress bar when enabled")
        check(enabledDoc.blocks.contains { if case .columns(_, let cols, _) = $0 { return cols.count == 2 } else { return false } }, "Expected 2 columns when enabled")
        check(enabledDoc.blocks.contains { if case .tabs(_, let tabs, _) = $0 { return tabs.count == 2 } else { return false } }, "Expected 2 tabs when enabled")

        if case .paragraph(_, let inlines, _) = enabledDoc.blocks.first {
            let hasHighlight = inlines.contains { if case .highlight(let c, _) = $0 { return c == "green" } else { return false } }
            let hasSup = inlines.contains { if case .superscript = $0 { return true } else { return false } }
            let hasSub = inlines.contains { if case .subscriptText = $0 { return true } else { return false } }
            let hasKbd = inlines.contains { if case .keyboard("Cmd+K") = $0 { return true } else { return false } }
            let hasBadge = inlines.contains { if case .badge(let c, let l) = $0 { return c == "blue" && l == "Beta" } else { return false } }
            check(hasHighlight && hasSup && hasSub && hasKbd && hasBadge, "Expected all extended inline nodes when enabled")
        } else {
            check(false, "Expected first block to be paragraph")
        }

        let disabledDoc = MarkdownParser.parse(md, syntax: .allDisabled)
        let hasExtendedBlockWhenDisabled = disabledDoc.blocks.contains { block in
            switch block {
            case .columns, .tabs, .progressBar: return true
            default: return false
            }
        }
        check(!hasExtendedBlockWhenDisabled, "Extended blocks must not parse when disabled")
        if case .paragraph(_, let inlines, _) = disabledDoc.blocks.first {
            let hasExtendedInline = inlines.contains { inline in
                switch inline {
                case .highlight, .superscript, .subscriptText, .badge: return true
                default: return false
                }
            }
            check(!hasExtendedInline, "Extended inline nodes must remain plain text when disabled")
        }
    }

    static func testWikilinksBacklinksAndSearch() {
        let index = VaultLinkIndex()
        let notes: [String: String] = [
            "Alpha.md": "# Alpha\n\nSee [[Beta#Details|B]] and #project/swift.",
            "Beta.md": "---\naliases: [SecondNote]\n---\n# Beta\n## Details\nMentions Alpha without brackets."
        ]
        index.rebuild(from: notes, syntax: .allEnabled)

        check(index.resolveWikilink("SecondNote") == "Beta.md", "Alias resolution failed")
        check(index.outgoingLinks(for: "Alpha.md").count == 1, "Expected 1 outgoing link")

        let betaBacklinks = index.backlinks(for: "Beta.md")
        check(betaBacklinks.contains { $0.sourceRelativePath == "Alpha.md" && !$0.isUnlinkedMention }, "Expected linked backlink from Alpha")

        let alphaBacklinks = index.backlinks(for: "Alpha.md")
        check(alphaBacklinks.contains { $0.sourceRelativePath == "Beta.md" && $0.isUnlinkedMention }, "Expected unlinked mention from Beta")

        let tagResults = index.search(query: "tag:project")
        check(tagResults.count == 1 && tagResults.first?.relativePath == "Alpha.md", "Nested tag search failed")
    }

    static func testVaultRenamePropagatesWikilinksAndIgnoresObsidian() {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("TextraVaultTest-\(UUID().uuidString)", isDirectory: true)
        let obsidianDir = tempRoot.appendingPathComponent(".obsidian", isDirectory: true)

        do {
            try fm.createDirectory(at: obsidianDir, withIntermediateDirectories: true)
            try "{}".write(to: obsidianDir.appendingPathComponent("app.json"), atomically: true, encoding: .utf8)
            try "# OldNote\n\nContent.".write(to: tempRoot.appendingPathComponent("OldNote.md"), atomically: true, encoding: .utf8)
            try "# Referrer\n\nCheck [[OldNote|Alias]] and [[OldNote#Section]].".write(to: tempRoot.appendingPathComponent("Referrer.md"), atomically: true, encoding: .utf8)

            let suiteName = "TextraTestDefaults-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: suiteName)!
            let tempCache = fm.temporaryDirectory.appendingPathComponent("TextraTestCache-\(UUID().uuidString)", isDirectory: true)
            let manager = VaultManager(defaults: defaults, fileManager: fm, cacheDirectoryOverride: tempCache)
            defer {
                try? fm.removeItem(at: tempCache)
                defaults.removePersistentDomain(forName: suiteName)
            }
            try manager.openVault(at: tempRoot, syntax: .allEnabled)

            check(!manager.rootNodes.contains { $0.name == ".obsidian" }, ".obsidian folder must be ignored")
            check(manager.rootNodes.count == 2, "Expected 2 root markdown nodes")

            let newPath = try manager.renameNode(from: "OldNote.md", toNewName: "RenamedNote", syntax: .allEnabled)
            check(newPath == "RenamedNote.md", "Renamed path mismatch")

            let referrer = try manager.readNote(relativePath: "Referrer.md")
            check(referrer.rawText.contains("[[RenamedNote|Alias]]"), "Alias wikilink was not updated after rename")
            check(referrer.rawText.contains("[[RenamedNote#Section]]"), "Heading wikilink was not updated after rename")

            _ = try manager.createFolder(named: "Archive", syntax: .allEnabled)
            let nestedDir = try manager.createFolder(named: "2026", inFolder: "Archive", syntax: .allEnabled)
            check(nestedDir == "Archive/2026", "Nested folder creation failed")

            let movedIntoFolder = try manager.moveNode(from: "RenamedNote.md", toFolder: "Archive", syntax: .allEnabled)
            check(movedIntoFolder == "Archive/RenamedNote.md", "Expected note moved into Archive")
            check(manager.linkIndex.entriesByPath["Archive/RenamedNote.md"] != nil, "Index missing moved note inside Archive")
            check(manager.linkIndex.entriesByPath["RenamedNote.md"] == nil, "Old root path still present in index after move")

            let movedToRoot = try manager.moveNode(from: "Archive/RenamedNote.md", toFolder: nil, syntax: .allEnabled)
            check(movedToRoot == "RenamedNote.md", "Expected note moved back to vault root")

            var rejectedSelfMove = false
            do {
                _ = try manager.moveNode(from: "Archive", toFolder: "Archive/2026", syntax: .allEnabled)
            } catch {
                rejectedSelfMove = true
            }
            check(rejectedSelfMove, "Moving folder into its own descendant must throw")

            try? fm.removeItem(at: tempRoot)
            defaults.removePersistentDomain(forName: suiteName)
        } catch {
            check(false, "Vault test threw unexpected error: \(error)")
        }
    }

    static func testFootnotesParsingAndRoundTrip() {
        let md = """
        # Footnote Note

        Here is a claim[^1] and another[^note].

        [^1]: First citation with **bold** text.
        [^note]: Second citation spanning
          two indented lines.
        """
        let doc = MarkdownParser.parse(md, syntax: .allEnabled)
        check(doc.footnotes.count == 2, "Expected 2 footnote definitions")
        check(doc.footnotes.first?.id == "1", "Expected footnote id '1'")
        check(doc.footnotes.last?.id == "note", "Expected footnote id 'note'")

        if doc.blocks.count > 1, case .paragraph(_, let inlines, _) = doc.blocks[1] {
            let refs = inlines.compactMap { inline -> String? in
                if case .footnoteRef(let id) = inline { return id }
                return nil
            }
            check(refs == ["1", "note"], "Expected inline footnote references ['1', 'note']")
        } else {
            check(false, "Expected paragraph block at index 1")
        }

        let serialized = MarkdownSerializer.serialize(doc)
        check(serialized.contains("[^1]: First citation with **bold** text."), "Serialized footnote 1 missing")
        check(serialized.contains("[^note]: Second citation"), "Serialized footnote 'note' missing")
    }

    static func testSQLiteFTS5AndOmnisearchOperators() {
        let index = VaultLinkIndex()
        let notes: [String: String] = [
            "Projects/SwiftApp.md": "---\nstatus: active\naliases: [MacClient]\n---\n# SwiftApp\nBuilding a native macOS editor with SQLite3 FTS5.",
            "Archive/OldSpec.md": "---\nstatus: archived\n---\n# OldSpec\nMentions SwiftApp casually in notes."
        ]
        index.rebuild(from: notes, syntax: .allEnabled)

        let ftsHits = index.search(query: "SQLite3")
        check(ftsHits.count == 1 && ftsHits.first?.relativePath == "Projects/SwiftApp.md", "FTS5 query failed")

        let propHits = index.search(query: "prop:status=active")
        check(propHits.count == 1 && propHits.first?.relativePath == "Projects/SwiftApp.md", "prop: operator failed")

        let pathHits = index.search(query: "path:Archive")
        check(pathHits.count == 1 && pathHits.first?.relativePath == "Archive/OldSpec.md", "path: operator failed")

        let regexHits = index.search(query: #"FTS\d"#, isRegex: true, caseSensitive: true)
        check(regexHits.count == 1 && regexHits.first?.relativePath == "Projects/SwiftApp.md", "Regex search failed")

        let ranked = index.search(query: "SwiftApp", useOmnisearchRanking: true)
        check(ranked.first?.relativePath == "Projects/SwiftApp.md", "Omnisearch title ranking failed")
    }

    static func testNestedTagTree() {
        let index = VaultLinkIndex()
        let notes: [String: String] = [
            "A.md": "Working on #work/swift/macos",
            "B.md": "Also #work/design and #personal"
        ]
        index.rebuild(from: notes, syntax: .allEnabled)

        let tree = index.nestedTagTree()
        check(tree.count == 2, "Expected 2 root tags (personal, work)")
        let workNode = tree.first { $0.name == "work" }
        check(workNode?.noteCount == 2, "Expected work tag to aggregate 2 notes")
        check(workNode?.children.count == 2, "Expected 2 child tags under work")
        let swiftNode = workNode?.children.first { $0.name == "swift" }
        check(swiftNode?.children.first?.fullPath == "work/swift/macos", "Expected nested leaf fullPath")
    }

    static func testKnowledgeGraphGlobalLocalAndPhysics() {
        let index = VaultLinkIndex()
        let notes: [String: String] = [
            "Hub.md": "# Hub\nLinks to [[SpokeA]] and [[MissingNote]].",
            "SpokeA.md": "# SpokeA\nLinks to [[SpokeB]].",
            "SpokeB.md": "# SpokeB\nLeaf note.",
            "Lonely.md": "# Lonely\nOrphan note."
        ]
        index.rebuild(from: notes, syntax: .allEnabled)

        let globalNoOrphans = KnowledgeGraphEngine.buildGlobalGraph(
            from: index,
            filter: GraphFilterOptions(showOrphans: false, showUnresolved: true)
        )
        check(!globalNoOrphans.nodes.contains { $0.relativePath == "Lonely.md" }, "Orphan should be excluded")
        check(globalNoOrphans.nodes.contains { $0.isUnresolved && $0.title == "MissingNote" }, "Unresolved node expected")

        var local1 = KnowledgeGraphEngine.buildLocalGraph(around: "Hub.md", from: index, depth: 1, showUnresolved: false)
        check(local1.nodes.count == 2, "Depth 1 local graph around Hub should contain Hub + SpokeA")

        let local2 = KnowledgeGraphEngine.buildLocalGraph(around: "Hub.md", from: index, depth: 2, showUnresolved: false)
        check(local2.nodes.count == 3, "Depth 2 local graph around Hub should reach SpokeB")

        let beforeX = local1.nodes[1].x
        KnowledgeGraphEngine.stepPhysics(nodes: &local1.nodes, edges: local1.edges)
        check(local1.nodes[1].x != beforeX || local1.nodes[1].vx != 0, "Physics step should update node kinematics")

        // Verify label-aware collision separation prevents long-title label boxes from overlapping.
        var crowdedNodes = [
            GraphNode(id: "a", title: "05 - Dataview & Tasks Showcase", relativePath: "a.md", isUnresolved: false, tags: [], x: 0, y: 0),
            GraphNode(id: "b", title: "03 - Tables, Formulas & Outliner", relativePath: "b.md", isUnresolved: false, tags: [], x: 10, y: 0),
            GraphNode(id: "c", title: "02 - Extended Syntax & Widgets", relativePath: "c.md", isUnresolved: false, tags: [], x: -10, y: 0)
        ]
        let crowdedEdges = [GraphEdge(sourceID: "a", targetID: "b"), GraphEdge(sourceID: "a", targetID: "c")]
        for _ in 0..<120 {
            KnowledgeGraphEngine.stepPhysics(nodes: &crowdedNodes, edges: crowdedEdges, repulsion: 5000, springLength: 120)
        }
        for i in 0..<crowdedNodes.count {
            for j in (i + 1)..<crowdedNodes.count {
                let s1 = KnowledgeGraphEngine.estimatedLabelHalfSize(for: crowdedNodes[i])
                let s2 = KnowledgeGraphEngine.estimatedLabelHalfSize(for: crowdedNodes[j])
                let dx = abs(crowdedNodes[i].x - crowdedNodes[j].x)
                let dy = abs(crowdedNodes[i].y - crowdedNodes[j].y)
                check(dx >= (s1.halfW + s2.halfW - 2.0) || dy >= (s1.halfH + s2.halfH - 2.0), "Graph label boxes overlapped after settling")
            }
        }
    }

    static func testFileRecoverySnapshotsDiffAndRestore() {
        let fm = FileManager.default
        let tempCache = fm.temporaryDirectory.appendingPathComponent("TextraRecoveryTest-\(UUID().uuidString)", isDirectory: true)
        let store = FileRecoveryStore(baseCacheDirectory: tempCache, fileManager: fm, minimumAutoInterval: 90, maxSnapshotsPerNote: 3)
        let vaultID = UUID()

        let snap1 = store.captureSnapshotIfNeeded(vaultID: vaultID, relativePath: "Note.md", content: "Line 1\nLine 2", force: true, now: Date(timeIntervalSince1970: 1000))
        check(snap1 != nil, "First snapshot should be captured")

        // Throttled auto capture within 10s should be skipped
        let throttled = store.captureSnapshotIfNeeded(vaultID: vaultID, relativePath: "Note.md", content: "Line 1\nLine 2\nLine 3", force: false, now: Date(timeIntervalSince1970: 1010))
        check(throttled == nil, "Auto capture inside interval should throttle")

        // Forced capture should succeed
        let snap2 = store.captureSnapshotIfNeeded(vaultID: vaultID, relativePath: "Note.md", content: "Line 1\nLine 2\nLine 3", force: true, now: Date(timeIntervalSince1970: 1020))
        check(snap2 != nil, "Forced snapshot should be captured")

        let listed = store.listSnapshots(vaultID: vaultID, relativePath: "Note.md")
        check(listed.count == 2, "Expected 2 snapshots")

        if let firstSnap = listed.last {
            let restored = try? store.readSnapshot(firstSnap)
            check(restored == "Line 1\nLine 2", "Restored snapshot content mismatch")
            let diff = store.computeLineDiffSummary(current: "Line 1\nLine 2\nLine 3", snapshot: restored ?? "")
            check(diff.added == 1, "Expected 1 added line in current vs older snapshot")
        }

        try? fm.removeItem(at: tempCache)
    }

    static func testVaultWideFindAndReplace() {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("TextraReplaceVault-\(UUID().uuidString)", isDirectory: true)
        let tempCache = fm.temporaryDirectory.appendingPathComponent("TextraReplaceCache-\(UUID().uuidString)", isDirectory: true)
        let suiteName = "TextraReplaceDefaults-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!

        do {
            try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
            try "Hello legacy world\nAnother legacy line".write(to: tempRoot.appendingPathComponent("One.md"), atomically: true, encoding: .utf8)
            try "Only legacy here".write(to: tempRoot.appendingPathComponent("Two.md"), atomically: true, encoding: .utf8)

            let manager = VaultManager(defaults: defaults, fileManager: fm, cacheDirectoryOverride: tempCache)
            try manager.openVault(at: tempRoot, syntax: .allEnabled)

            let summary = try manager.replaceInVault(
                find: "legacy",
                replacement: "modern",
                isRegex: false,
                caseSensitive: false,
                syntax: .allEnabled
            )
            check(summary.filesModified == 2 && summary.replacementsMade == 3, "Expected 2 files and 3 replacements")

            let one = try manager.readNote(relativePath: "One.md")
            check(one.rawText.contains("modern") && !one.rawText.contains("legacy"), "Replaced text mismatch")

            if let vaultID = manager.activeVault?.id {
                let snaps = manager.recoveryStore.listSnapshots(vaultID: vaultID, relativePath: "One.md")
                check(snaps.count == 1, "Expected automatic recovery snapshot before replace")
            }

            try? fm.removeItem(at: tempRoot)
            try? fm.removeItem(at: tempCache)
            defaults.removePersistentDomain(forName: suiteName)
        } catch {
            check(false, "Find & replace test failed: \(error)")
        }
    }

    static func testJSONCanvasRoundTripAndSpecCompliance() {
        let n1 = JSONCanvasNode(id: "node-a", type: .text, x: 100, y: 200, width: 250, height: 120, color: "4", text: "Hello Canvas")
        let n2 = JSONCanvasNode(id: "node-b", type: .file, x: 420, y: 200, width: 260, height: 140, file: "Welcome.md")
        let edge = JSONCanvasEdge(id: "edge-1", fromNode: "node-a", fromSide: .right, toNode: "node-b", toSide: .left, toEnd: .arrow, label: "links")
        let doc = JSONCanvasDocument(nodes: [n1, n2], edges: [edge])

        let encoded = JSONCanvasCodec.encode(doc)
        check(encoded.contains("\"fromNode\" : \"node-a\""), "Encoded JSON Canvas missing fromNode")
        check(!encoded.contains("\"url\""), "Nil optional JSON Canvas properties should be omitted")

        let decoded = JSONCanvasCodec.decode(encoded)
        check(decoded == doc, "JSON Canvas round-trip mismatch")
    }

    static func testLaTeXMathParserAndMarkdownIntegration() {
        let nodes = LaTeXParser.parse(#"\frac{-b \pm \sqrt{b^2 - 4ac}}{2a}"#)
        let hasFraction = nodes.contains { node in
            if case .fraction(let num, let den) = node {
                return !num.isEmpty && !den.isEmpty
            }
            return false
        }
        check(hasFraction, "LaTeX parser should produce fraction node")

        let matrixNodes = LaTeXParser.parse(#"\begin{pmatrix} 1 & 2 \\ 3 & 4 \end{pmatrix}"#)
        let hasMatrix = matrixNodes.contains { node in
            if case .matrix(let kind, let rows) = node {
                return kind == .paren && rows.count == 2 && rows[0].count == 2
            }
            return false
        }
        check(hasMatrix, "LaTeX parser should parse pmatrix environment")

        let md = """
        Inline $E = mc^2$ and price $100 untouched.

        $$
        \\sum_{i=1}^{n} i^2
        $$
        """
        let doc = MarkdownParser.parse(md, syntax: .allEnabled)
        check(doc.blocks.count == 2, "Expected paragraph + mathBlock")
        if case .paragraph(_, let inlines, _) = doc.blocks[0] {
            let mathCount = inlines.filter { if case .inlineMath = $0 { return true } else { return false } }.count
            check(mathCount == 1, "Expected 1 inline math span (and $100 ignored)")
        } else {
            check(false, "Expected paragraph at index 0")
        }
        if case .mathBlock(_, let latex, _) = doc.blocks[1] {
            check(latex.contains("\\sum"), "Expected display math block content")
        } else {
            check(false, "Expected mathBlock at index 1")
        }
    }

    static func testMermaidParserAllDiagramTypes() {
        if case .flowchart(let dir, let nodes, let edges) = MermaidParser.parse("flowchart LR\nA[Start] --> B{Check}\nB -->|Yes| C((End))") {
            check(dir == .leftRight && nodes.count == 3 && edges.count == 2, "Flowchart parsing mismatch")
            check(nodes[1].shape == .diamond && nodes[2].shape == .circle, "Flowchart shapes mismatch")
        } else {
            check(false, "Expected flowchart diagram")
        }

        if case .sequence(let participants, let messages) = MermaidParser.parse("sequenceDiagram\nAlice->>Bob: Hello\nBob-->>Alice: Hi") {
            check(participants == ["Alice", "Bob"] && messages.count == 2 && messages[1].isDashed, "Sequence diagram mismatch")
        } else {
            check(false, "Expected sequence diagram")
        }

        if case .state(let states, let transitions) = MermaidParser.parse("stateDiagram-v2\n[*] --> Idle\nIdle --> Running : start") {
            check(states.count == 3 && transitions.count == 2, "State diagram mismatch")
        } else {
            check(false, "Expected state diagram")
        }

        if case .pie(let title, let slices) = MermaidParser.parse("pie title Languages\n\"Swift\" : 70\n\"Other\" : 30") {
            check(title == "Languages" && slices.count == 2, "Pie diagram mismatch")
        } else {
            check(false, "Expected pie diagram")
        }

        if case .mindmap(let root) = MermaidParser.parse("mindmap\n  root((Textra))\n    Markdown\n    Canvas") {
            check(root.title == "Textra" && root.children.count == 2, "Mindmap parsing mismatch")
        } else {
            check(false, "Expected mindmap diagram")
        }

        if case .gantt(let title, let sections) = MermaidParser.parse("gantt\ntitle Roadmap\nsection Phase 3\nCanvas :done, c1, 3d") {
            check(title == "Roadmap" && sections.count == 1 && sections[0].tasks.first?.isDone == true, "Gantt parsing mismatch")
        } else {
            check(false, "Expected gantt diagram")
        }
    }

    static func testFreehandSketchCodecAndVaultRecognition() {
        let el = SketchElement(kind: .arrow, x: 10, y: 20, width: 120, height: 60, strokeColor: "blue")
        let doc = SketchDocument(elements: [el])
        let encoded = SketchCodec.encode(doc)
        let decoded = SketchCodec.decode(encoded)
        check(decoded == doc, "Sketch round-trip mismatch")

        let kind = VaultFileKind.classify(url: URL(fileURLWithPath: "/tmp/Diagram.textrasketch"), isDirectory: false)
        check(kind == .sketch, "Expected .textrasketch to classify as .sketch")
    }

    static func testVaultCreateCanvasAndSketch() {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("TextraPhase3Vault-\(UUID().uuidString)", isDirectory: true)
        let tempCache = fm.temporaryDirectory.appendingPathComponent("TextraPhase3Cache-\(UUID().uuidString)", isDirectory: true)
        let suiteName = "TextraPhase3Defaults-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!

        do {
            try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
            let manager = VaultManager(defaults: defaults, fileManager: fm, cacheDirectoryOverride: tempCache)
            try manager.openVault(at: tempRoot, syntax: .allEnabled)

            let canvasPath = try manager.createCanvas(named: "Architecture", syntax: .allEnabled)
            check(canvasPath == "Architecture.canvas", "Expected Architecture.canvas path")
            let canvasDoc = try manager.readNote(relativePath: canvasPath)
            check(canvasDoc.fileKind == .canvas && canvasDoc.title == "Architecture", "Canvas readNote mismatch")
            check(JSONCanvasCodec.decode(canvasDoc.rawText).nodes.count == 1, "Starter canvas should contain 1 node")

            let sketchPath = try manager.createSketch(named: "Wireframe", syntax: .allEnabled)
            check(sketchPath == "Wireframe.textrasketch", "Expected Wireframe.textrasketch path")
            let sketchDoc = try manager.readNote(relativePath: sketchPath)
            check(sketchDoc.fileKind == .sketch && sketchDoc.title == "Wireframe", "Sketch readNote mismatch")

            try? fm.removeItem(at: tempRoot)
            try? fm.removeItem(at: tempCache)
            defaults.removePersistentDomain(forName: suiteName)
        } catch {
            check(false, "Phase 3 vault test threw unexpected error: \(error)")
        }
    }

    static func testDataviewInlineFieldsAndQueries() {
        let index = VaultLinkIndex()
        let notes: [String: String] = [
            "Projects/Alpha.md": "---\nstatus: active\n---\n# Alpha\nrating:: 9\nThis has [owner:: Alice] and #project/swift.",
            "Projects/Beta.md": "---\nstatus: paused\n---\n# Beta\nrating:: 4\nThis has [owner:: Bob] and #project/design."
        ]
        index.rebuild(from: notes, syntax: .allEnabled)
        let entries = Array(index.entriesByPath.values)

        let inlineAlpha = DataviewEngine.extractInlineFields(from: notes["Projects/Alpha.md"]!)
        check(inlineAlpha["rating"] == "9" && inlineAlpha["owner"] == "Alice", "Dataview inline field extraction failed")

        if let tableQuery = DataviewEngine.parseQuery("TABLE status, rating AS Score\nFROM #project\nWHERE rating > 5\nSORT rating DESC") {
            let result = DataviewEngine.evaluate(tableQuery, entries: entries)
            if case .table(let headers, let rows) = result {
                check(headers == ["Note", "status", "Score"], "Dataview TABLE headers mismatch")
                check(rows.count == 1 && rows[0].title == "Alpha" && rows[0].cells == ["active", "9"], "Dataview TABLE evaluation mismatch")
            } else {
                check(false, "Expected Dataview table result")
            }
        } else {
            check(false, "Failed to parse Dataview TABLE query")
        }

        let base = DataviewEngine.buildBaseRows(folderFilter: "Projects", entries: entries)
        check(base.rows.count == 2 && base.columns.contains("rating") && base.columns.contains("owner"), "Bases folder row builder mismatch")
    }

    static func testTasksParserRecurrenceAndQueries() {
        let index = VaultLinkIndex()
        let raw = """
        # Sprint
        - [ ] Ship Phase 4 ⏫ 🔁 every week 📅 2026-11-28 #release
        - [ ] Clean backlog 🔽 📅 2026-12-05
        - [x] Done item ✅ 2026-11-27
        """
        index.rebuild(from: ["Sprint.md": raw], syntax: .allEnabled)
        let tasks = TasksEngine.extractTasks(from: Array(index.entriesByPath.values))
        check(tasks.count == 3, "Expected 3 extracted tasks")

        let highTask = tasks.first { $0.priority == .high }
        check(highTask != nil && highTask?.recurrence?.unit == .week, "Expected high priority weekly recurring task")

        let highOpen = TasksEngine.evaluateQuery("not done\npriority is high", tasks: tasks)
        check(highOpen.count == 1 && highOpen.first?.cleanText == "Ship Phase 4 #release" && highOpen.first?.tags == ["release"], "Tasks query filter failed")

        if let highTask {
            let toggled = TasksEngine.toggleTask(highTask, in: raw, today: Date(timeIntervalSince1970: 1_795_824_000))
            check(toggled.contains("- [x] Ship Phase 4"), "Completed task line missing")
            check(toggled.contains("- [ ] Ship Phase 4") && toggled.contains("2026-12-05"), "Recurring task should spawn next week occurrence")
        }
    }

    static func testPeriodicNotesPathsAndCalendarActivity() {
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 11
        comps.day = 28
        let date = Calendar(identifier: .gregorian).date(from: comps)!

        let daily = PeriodicNotesEngine.spec(for: date, granularity: .daily, dailyFolder: "Daily Notes")
        let weekly = PeriodicNotesEngine.spec(for: date, granularity: .weekly, dailyFolder: "Daily Notes")
        let monthly = PeriodicNotesEngine.spec(for: date, granularity: .monthly, dailyFolder: "Daily Notes")
        let quarterly = PeriodicNotesEngine.spec(for: date, granularity: .quarterly, dailyFolder: "Daily Notes")
        let yearly = PeriodicNotesEngine.spec(for: date, granularity: .yearly, dailyFolder: "Daily Notes")

        check(daily.relativePath == "Daily Notes/2026-11-28.md", "Daily note path mismatch")
        check(weekly.relativePath.hasPrefix("Periodic/Weekly/2026-W"), "Weekly note path mismatch")
        check(monthly.relativePath == "Periodic/Monthly/2026-11.md", "Monthly note path mismatch")
        check(quarterly.relativePath == "Periodic/Quarterly/2026-Q4.md", "Quarterly note path mismatch")
        check(yearly.relativePath == "Periodic/Yearly/2026.md", "Yearly note path mismatch")

        let index = VaultLinkIndex()
        index.rebuild(from: ["Daily Notes/2026-11-28.md": "# Today", "Daily Notes/2026-11-05.md": "# Earlier"], syntax: .allEnabled)
        let activeDays = PeriodicNotesEngine.daysWithNotes(
            inMonth: date,
            entries: Array(index.entriesByPath.values),
            dailyFolder: "Daily Notes"
        )
        check(activeDays == [5, 28], "Calendar activity dots mismatch")
    }

    static func testTemplaterExpressionsPromptsCursorAndFolderRules() {
        var comps = DateComponents()
        comps.year = 2026
        comps.month = 11
        comps.day = 28
        let fixedNow = Calendar(identifier: .gregorian).date(from: comps)!

        let template = """
        Title: <% tp.file.title %>
        Folder: <% tp.file.folder %>
        Date: <% tp.date.now("yyyy-MM-dd") %>
        Tomorrow: <% tp.date.tomorrow("yyyy-MM-dd") %>
        Topic: <% tp.system.prompt("Topic", "General") %>
        Body: <% tp.file.cursor() %>End
        """
        let prompts = TemplaterEngine.extractPrompts(from: template)
        check(prompts.count == 1 && prompts[0].promptText == "Topic" && prompts[0].defaultValue == "General", "Templater prompt extraction failed")

        let rendered = TemplaterEngine.render(
            template,
            noteTitle: "Sync",
            folderPath: "Meetings",
            promptAnswers: [prompts[0].rawToken: "Architecture"],
            now: fixedNow
        )
        check(rendered.renderedText.contains("Title: Sync"), "tp.file.title failed")
        check(rendered.renderedText.contains("Folder: Meetings"), "tp.file.folder failed")
        check(rendered.renderedText.contains("Date: 2026-11-28"), "tp.date.now failed")
        check(rendered.renderedText.contains("Tomorrow: 2026-11-29"), "tp.date.tomorrow failed")
        check(rendered.renderedText.contains("Topic: Architecture"), "tp.system.prompt substitution failed")
        check(!rendered.renderedText.contains("tp.file.cursor"), "Cursor token should be stripped")
        check(rendered.cursorOffset != nil, "Expected non-nil cursorOffset")

        let rules = [FolderTemplateRule(folderPath: "Meetings", templateRelativePath: "Templates/Meeting Note.md")]
        let matched = TemplaterEngine.matchingTemplate(forFolder: "Meetings", rules: rules)
        check(matched?.templateRelativePath == "Templates/Meeting Note.md", "Folder template rule matching failed")
    }

    static func testKanbanParsingCardMoveAndSerialization() {
        let rawBoard = """
        ---
        kanban-plugin: board
        ---

        ## To Do
        - [ ] Design [[Roadmap]] #v1
        - [ ] Write docs

        ## Done
        - [x] Setup repo
        """
        check(KanbanEngine.isKanbanDocument(rawBoard), "Expected kanban-plugin frontmatter detection")
        var board = KanbanEngine.parse(rawBoard)
        check(board.columns.count == 2, "Expected 2 Kanban columns")
        check(board.columns[0].cards.count == 2 && board.columns[1].cards.count == 1, "Kanban card counts mismatch")
        check(board.columns[0].cards[0].linkedNote == "Roadmap" && board.columns[0].cards[0].tags == ["v1"], "Kanban card metadata extraction failed")

        let cardToMove = board.columns[0].cards[0].id
        let doneColID = board.columns[1].id
        KanbanEngine.moveCard(cardID: cardToMove, toColumnID: doneColID, in: &board)
        KanbanEngine.toggleCard(cardID: cardToMove, in: &board)
        check(board.columns[0].cards.count == 1 && board.columns[1].cards.count == 2, "Kanban card move mismatch")
        check(board.columns[1].cards[1].isCompleted, "Kanban toggleCard failed")

        let serialized = KanbanEngine.serialize(board)
        check(KanbanEngine.isKanbanDocument(serialized), "Serialized Kanban board must remain valid")
        let reparsed = KanbanEngine.parse(serialized)
        check(reparsed.columns[1].cards.count == 2, "Kanban serialization round-trip mismatch")

        // Verify wikilinks with aliases, Cyrillic/nested trailing tags, and #heading exclusion.
        let richRawBoard = """
        ---
        kanban-plugin: board
        ---

        ## Backlog
        - [ ] Сверить бюджет с [[Астрономия/02 - Экспедиция на Марс|заметкой миссии]] #марс #финансы/2026
        - [ ] Проверить [[Note#Section]] и `code #notATag`
        - [ ] Починить #срочно задачу #баг #Баг
        """
        let richBoard = KanbanEngine.parse(richRawBoard)
        check(richBoard.columns.count == 1 && richBoard.columns[0].cards.count == 3, "Rich Kanban board card count mismatch")

        let card0 = richBoard.columns[0].cards[0]
        check(card0.linkedNote == "Астрономия/02 - Экспедиция на Марс", "Aliased wikilink note path extraction failed")
        check(card0.tags == ["марс", "финансы/2026"], "Cyrillic/nested Kanban tag extraction failed: \(card0.tags)")
        let split0 = KanbanEngine.splitDisplayBodyAndTrailingTags(from: card0.title)
        check(split0.displayBody == "Сверить бюджет с [[Астрономия/02 - Экспедиция на Марс|заметкой миссии]]", "Unexpected split displayBody: \(split0.displayBody)")
        check(split0.trailingTags == ["марс", "финансы/2026"], "Unexpected trailingTags: \(split0.trailingTags)")

        let card1 = richBoard.columns[0].cards[1]
        check(card1.linkedNote == "Note", "Heading wikilink linkedNote failed")
        check(card1.tags.isEmpty, "Wikilink #Section or inline code #notATag should not be parsed as tags: \(card1.tags)")
        let split1 = KanbanEngine.splitDisplayBodyAndTrailingTags(from: card1.title)
        check(split1.displayBody == card1.title && split1.trailingTags.isEmpty, "Heading/code card should not extract trailingTags")

        let card2 = richBoard.columns[0].cards[2]
        check(card2.tags == ["срочно", "баг"], "Case-insensitive Kanban tag deduplication failed: \(card2.tags)")
        let split2 = KanbanEngine.splitDisplayBodyAndTrailingTags(from: card2.title)
        check(split2.displayBody == "Починить #срочно задачу", "Mid-sentence tag should remain in displayBody: \(split2.displayBody)")
        check(split2.trailingTags == ["баг"], "Trailing tags deduplication mismatch: \(split2.trailingTags)")

        let richSerialized = KanbanEngine.serialize(richBoard)
        let richReparsed = KanbanEngine.parse(richSerialized)
        check(richReparsed.columns[0].cards.map(\.title) == richBoard.columns[0].cards.map(\.title), "Rich Kanban cards round-trip lost raw Markdown")
    }

    static func testOutlinerHierarchyIndentAndZoom() {
        let md = """
        - Root A
          - Child A1
        - Root B
        """
        var items = OutlinerEngine.parse(md)
        check(items.count == 3, "Expected 3 outline items")
        check(items[0].indentLevel == 0 && items[1].indentLevel == 1 && items[2].indentLevel == 0, "Outline indent parsing failed")

        // Indent Root B (and verify moveSubtree moves Root B before Root A with Child A1 intact).
        let movedIdx = OutlinerEngine.moveSubtree(at: 2, direction: -1, in: &items)
        check(movedIdx == 0 && items[0].text == "Root B", "Outliner moveSubtree up failed")

        // Indent Child under Root B.
        check(OutlinerEngine.indentItem(at: 1, in: &items), "Outliner indentItem failed")
        check(items[1].indentLevel == 1 && items[2].indentLevel == 2, "Subtree indent did not cascade to child")

        let range = OutlinerEngine.subtreeRange(forIndex: 0, in: items)
        check(range == 0...2, "Outliner Branch Zoom subtree range mismatch")

        check(OutlinerEngine.outdentItem(at: 1, in: &items), "Outliner outdentItem failed")
        check(items[1].indentLevel == 0 && items[2].indentLevel == 1, "Subtree outdent mismatch")

        let serialized = OutlinerEngine.serialize(items)
        check(serialized.contains("- Root B\n- Root A\n  - Child A1"), "Outliner serialize mismatch")
    }

    static func testAdvancedTablesFormulaEvaluator() {
        let md = """
        | Item | Price | Qty |
        | :--- | ---: | ---: |
        | Alpha | 10 | 2 |
        | Beta | 20 | 4 |
        | Total | =SUM(ABOVE) | =AVG(ABOVE) |
        """
        guard let table = AdvancedTablesEngine.extractFirstTable(from: md) else {
            check(false, "Failed to extract first Markdown table")
            return
        }
        check(table.headers == ["Item", "Price", "Qty"], "Extracted table headers mismatch")
        check(table.alignments == [.left, .right, .right], "Extracted table alignments mismatch")
        check(AdvancedTablesEngine.evaluateCell("=SUM(ABOVE)", rowIndex: 2, colIndex: 1, rows: table.rows) == "30", "SUM(ABOVE) mismatch")
        check(AdvancedTablesEngine.evaluateCell("=AVG(ABOVE)", rowIndex: 2, colIndex: 2, rows: table.rows) == "3", "AVG(ABOVE) mismatch")
        check(AdvancedTablesEngine.evaluateCell("=MIN(B1:C2)", rowIndex: 2, colIndex: 0, rows: table.rows) == "2", "MIN(B1:C2) mismatch")
        check(AdvancedTablesEngine.evaluateCell("=MAX(B1:B2)", rowIndex: 2, colIndex: 0, rows: table.rows) == "20", "MAX(B1:B2) mismatch")
        check(AdvancedTablesEngine.evaluateCell("=COUNT(LEFT)", rowIndex: 0, colIndex: 2, rows: table.rows) == "1", "COUNT(LEFT) mismatch")
    }

    static func testSpacedRepetitionSM2SchedulingAndExtraction() {
        let index = VaultLinkIndex()
        let deckMarkdown = """
        ---
        tags: [flashcards]
        ---
        # Swift Deck
        ## Single-Direction (`::`)
        What protocol supports observation? :: Observable
        ## Bidirectional (`:::`)
        Protocol ::: Concrete Type
        Multi question
        ?
        Multi answer
        """
        index.rebuild(from: ["Study/Swift.md": deckMarkdown], syntax: .allEnabled)
        let cards = SpacedRepetitionEngine.extractCards(from: Array(index.entriesByPath.values))
        check(cards.count == 4, "Expected 4 flashcards (1 single + 2 bidirectional + 1 multi-line), got \(cards.count)")

        let initial = SM2ReviewState(cardID: cards[0].id)
        let r1 = SpacedRepetitionEngine.review(state: initial, rating: .good)
        check(r1.repetitions == 1 && r1.intervalDays == 1, "First SM-2 good review should schedule 1 day")
        let r2 = SpacedRepetitionEngine.review(state: r1, rating: .good)
        check(r2.repetitions == 2 && r2.intervalDays == 6, "Second SM-2 good review should schedule 6 days")
        let r3 = SpacedRepetitionEngine.review(state: r2, rating: .good)
        check(r3.repetitions == 3 && r3.intervalDays >= 12, "Third SM-2 good review should multiply by ease factor")
        let lapse = SpacedRepetitionEngine.review(state: r3, rating: .again)
        check(lapse.repetitions == 0 && lapse.intervalDays == 1, "SM-2 Again rating must reset repetitions")
    }

    static func testFolderNotesAndIconizeSettings() {
        let fm = FileManager.default
        let suiteName = "TextraPhase5Tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        let tempStorage = fm.temporaryDirectory.appendingPathComponent("TextraP5Storage-\(UUID().uuidString)", isDirectory: true)
        let settings = AppSettings(defaults: defaults, storageDirectoryOverride: tempStorage)
        settings.setCustomIcon("🚀", forRelativePath: "Projects")
        settings.editorFontFamily = .serif
        settings.editorMaxWidth = 900
        settings.headingScale = 1.2
        settings.compactSidebar = true

        let reloaded = AppSettings(defaults: defaults, storageDirectoryOverride: tempStorage)
        check(reloaded.customIcon(forRelativePath: "Projects") == "🚀", "Iconize custom icon did not persist")
        check(reloaded.editorFontFamily == .serif && reloaded.editorMaxWidth == 900 && reloaded.headingScale == 1.2 && reloaded.compactSidebar, "Style Settings did not persist")

        do {
            let tempRoot = fm.temporaryDirectory.appendingPathComponent("TextraP5-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)
            let manager = VaultManager(defaults: defaults, cacheDirectoryOverride: tempStorage)
            try manager.createStarterVault(at: tempRoot, syntax: .allEnabled)

            let kanbanPath = try manager.createKanbanBoard(named: "Roadmap Board", syntax: .allEnabled)
            let kanbanDoc = try manager.readNote(relativePath: kanbanPath)
            check(KanbanEngine.isKanbanDocument(kanbanDoc.rawText), "Created Kanban board missing kanban-plugin frontmatter")

            _ = try manager.createFolder(named: "Engineering", syntax: .allEnabled)
            let folderNote = try manager.openOrCreateFolderNote(forFolder: "Engineering", syntax: .allEnabled)
            check(folderNote == "Engineering/Engineering.md", "Expected Folder Note path Engineering/Engineering.md")
            let reopened = try manager.openOrCreateFolderNote(forFolder: "Engineering", syntax: .allEnabled)
            check(reopened == folderNote, "Reopening existing Folder Note should return same path")

            try? fm.removeItem(at: tempRoot)
            try? fm.removeItem(at: tempStorage)
            defaults.removePersistentDomain(forName: suiteName)
        } catch {
            check(false, "Phase 5 vault test threw unexpected error: \(error)")
        }
    }

    static func testCursorScopedOutlinerAndTables() {
        var toggleItems = [OutlineItem(indentLevel: 0, text: "Item", isTask: false, isCompleted: false)]
        OutlinerEngine.toggleTaskMode(at: 0, in: &toggleItems)
        check(toggleItems[0].isTask && !toggleItems[0].isCompleted, "toggleTaskMode should enable task checkbox")
        OutlinerEngine.toggleTaskMode(at: 0, in: &toggleItems)
        check(!toggleItems[0].isTask && !toggleItems[0].isCompleted, "toggleTaskMode should remove task checkbox")

        let mixedMarkdown = """
        # Overview

        - Alpha
          - Nested Alpha

        | First | Table |
        | :--- | :--- |
        | A | 1 |

        - Second A
        - Second B

        | Second | Table |
        | :--- | ---: |
        | X | 10 |
        | Y | 20 |
        """

        let lists = OutlinerEngine.extractLists(from: mixedMarkdown)
        check(lists.count == 2, "extractLists should ignore headings and tables, got \(lists.count)")
        check(OutlinerEngine.extractList(from: mixedMarkdown, atLine: 6) == nil, "Cursor on table must not match any list")

        if let secondList = OutlinerEngine.extractList(from: mixedMarkdown, atLine: 9) {
            check(secondList.items.map(\.text) == ["Second A", "Second B"], "Expected second list at cursor line 9")
            let replaced = OutlinerEngine.replaceList(
                in: mixedMarkdown,
                startLine: secondList.startLine,
                endLine: secondList.endLine,
                with: [OutlineItem(indentLevel: 0, text: "Updated Second", isTask: true, isCompleted: false)]
            )
            check(replaced.updatedMarkdown.contains("| First | Table |"), "Replacing scoped list must preserve tables")
            check(replaced.updatedMarkdown.contains("- [ ] Updated Second"), "Updated list item missing")
            check(!replaced.updatedMarkdown.contains("- Second A"), "Old scoped list item should be replaced")
        } else {
            check(false, "Failed to locate second list at line 9")
        }

        let insertedList = OutlinerEngine.insertList(in: mixedMarkdown, atLine: 1)
        check(insertedList.updatedMarkdown.contains("| Second | Table |"), "Inserting new list must preserve tables")
        check(OutlinerEngine.extractLists(from: insertedList.updatedMarkdown).count == 3, "Inserting list at empty line should add a 3rd list")

        let tables = AdvancedTablesEngine.extractAllTables(from: mixedMarkdown)
        check(tables.count == 2, "Expected 2 tables extracted, got \(tables.count)")
        check(AdvancedTablesEngine.extractTable(from: mixedMarkdown, atLine: 2) == nil, "Cursor on list must not match any table")
        if let secondTable = AdvancedTablesEngine.extractTable(from: mixedMarkdown, atLine: 13) {
            check(secondTable.headers == ["Second", "Table"], "Expected cursor at line 13 to select second table")
            var modified = secondTable
            modified.rows[0][0] = "UpdatedX"
            let updatedDoc = AdvancedTablesEngine.replaceTable(
                in: mixedMarkdown,
                targetRange: secondTable.startLine...secondTable.endLine,
                insertAtLine: nil,
                with: modified
            )
            check(updatedDoc.contains("| First | Table |"), "Editing second table must preserve first table")
            check(updatedDoc.contains("| UpdatedX | 10 |"), "Second table row update missing")
        } else {
            check(false, "Failed to select second table at cursor line 13")
        }

        let newTable = EditableMarkdownTable(headers: ["Col A", "Col B"], alignments: [.left, .left], rows: [["1", "2"]])
        let docWithInsertedTable = AdvancedTablesEngine.replaceTable(in: mixedMarkdown, targetRange: nil, insertAtLine: 1, with: newTable)
        check(AdvancedTablesEngine.extractAllTables(from: docWithInsertedTable).count == 3, "Inserting table at cursor line should create a 3rd table")
    }

    static func testPlainTextEscapeRoundTripForSimplifiedMode() {
        let literalSample = "Use *not italic*, **not bold**, ==not highlight==, [[not link]], $not math$"
        let doc = MarkdownDocument(blocks: [
            .paragraph(inlines: [.text(literalSample)], lineNumber: 1)
        ])
        let escapedMarkdown = MarkdownSerializer.serialize(doc, escapePlainText: true)
        check(escapedMarkdown.contains("\\*not italic\\*"), "Expected escaped asterisks in serialized WYSIWYG Markdown")
        check(escapedMarkdown.contains("\\[\\[not link\\]\\]"), "Expected escaped brackets in serialized WYSIWYG Markdown")

        let reparsed = MarkdownParser.parse(escapedMarkdown, syntax: .allEnabled)
        if case .paragraph(_, let inlines, _) = reparsed.blocks.first {
            let reconstructed = MarkdownInline.plainText(from: inlines)
            check(reconstructed == literalSample, "Round-trip unescape failed: got '\(reconstructed)'")
            let onlyPlainText = inlines.allSatisfy { if case .text = $0 { return true }; return false }
            check(onlyPlainText, "Escaped punctuation must remain plain .text without turning into bold/italic/highlight/wikilink")
        } else {
            check(false, "Expected paragraph block after reparsing escaped text")
        }
    }

    static func testVaultAssetResolutionAndImageEmbedParsing() {
        let vaultFiles = [
            "Notes/Sub/Topic.md",
            "Notes/Sub/diagram.png",
            "Assets/receipt 2026.png",
            "Docs/Manual.pdf"
        ]

        // Relative note path (./ and ../), percent-encoded space, and #page fragment resolution
        let relImg = VaultAssetResolver.resolveAssetRelativePath(
            "./diagram.png",
            fromNotePath: "Notes/Sub/Topic.md",
            allVaultFiles: vaultFiles
        )
        check(relImg == "Notes/Sub/diagram.png", "Relative ./ path should resolve to note folder")

        let parentAsset = VaultAssetResolver.resolveAssetRelativePath(
            "../../Assets/receipt%202026.png",
            fromNotePath: "Notes/Sub/Topic.md",
            allVaultFiles: vaultFiles
        )
        check(parentAsset == "Assets/receipt 2026.png", "Relative ../ and %20 path should resolve to vault root asset")

        let pdfRef = VaultAssetResolver.parseTargetFragment("Docs/Manual.pdf#page=4")
        check(pdfRef.cleanPath == "Docs/Manual.pdf" && pdfRef.pageNumber == 4, "PDF page fragment parsing failed")

        let sizeHint = VaultAssetResolver.parseImageDimensions(from: "420x240")
        check(sizeHint.width == 420 && sizeHint.height == 240, "Obsidian image dimension parsing failed")

        // All 3 embed syntaxes should produce .embed blocks & wikilink index records
        let sample = """
        ![[diagram.png|320]]

        ![Receipt](../../Assets/receipt%202026.png "2026")

        <img src="Docs/Manual.pdf#page=2" alt="Manual" />
        """
        let parsed = MarkdownParser.parse(sample, syntax: .allEnabled)
        let embedTargets = parsed.blocks.compactMap { block -> WikilinkReference? in
            if case .embed(_, let ref, _) = block { return ref }
            return nil
        }
        check(embedTargets.count == 3, "Expected 3 standalone embed blocks (wikilink, markdown, HTML), got \(embedTargets.count)")
        check(embedTargets.first?.alias == "320", "Wikilink embed width alias mismatch")
        check(embedTargets[1].target == "../../Assets/receipt 2026.png", "Markdown embed path mismatch")
        check(
            VaultAssetResolver.resolveAssetRelativePath(
                embedTargets[1].target,
                fromNotePath: "Notes/Sub/Topic.md",
                allVaultFiles: vaultFiles
            ) == "Assets/receipt 2026.png",
            "Resolved Markdown embed path mismatch"
        )
        check(embedTargets[2].target == "Docs/Manual.pdf" && embedTargets[2].heading == "page=2", "HTML embed fragment mismatch")
    }

    static func testTutorialVaultBuilder() {
        let fm = FileManager.default
        let suiteName = "TextraTutorialTest-\(UUID().uuidString)"
        guard let defaults = UserDefaults(suiteName: suiteName) else {
            check(false, "Could not create isolated UserDefaults suite")
            return
        }
        let tempStorage = fm.temporaryDirectory.appendingPathComponent("TextraTutStorage-\(UUID().uuidString)", isDirectory: true)
        let emptyTarget = fm.temporaryDirectory.appendingPathComponent("TextraTutEmpty-\(UUID().uuidString)", isDirectory: true)
        let occupiedParent = fm.temporaryDirectory.appendingPathComponent("TextraTutOccupied-\(UUID().uuidString)", isDirectory: true)

        defer {
            try? fm.removeItem(at: tempStorage)
            try? fm.removeItem(at: emptyTarget)
            try? fm.removeItem(at: occupiedParent)
            defaults.removePersistentDomain(forName: suiteName)
        }

        do {
            try fm.createDirectory(at: emptyTarget, withIntermediateDirectories: true)
            let resolvedEmpty = try TutorialVaultBuilder.resolveTargetDirectory(selectedURL: emptyTarget, fileManager: fm)
            check(resolvedEmpty.standardizedFileURL == emptyTarget.standardizedFileURL, "Empty selected directory should be used directly")

            try fm.createDirectory(at: occupiedParent, withIntermediateDirectories: true)
            let markerFile = occupiedParent.appendingPathComponent("existing.txt")
            try "keep".write(to: markerFile, atomically: true, encoding: .utf8)

            let resolvedSubfolder = try TutorialVaultBuilder.resolveTargetDirectory(selectedURL: occupiedParent, fileManager: fm)
            check(resolvedSubfolder.lastPathComponent == "Textra Tutorial", "Non-empty parent should create Textra Tutorial subfolder")

            let manager = VaultManager(defaults: defaults, cacheDirectoryOverride: tempStorage)
            let finalURL = try manager.createTutorialVault(at: occupiedParent, syntax: .allEnabled)
            check(finalURL.standardizedFileURL == resolvedSubfolder.standardizedFileURL, "Created tutorial vault URL mismatch")

            let expectedCategories = [
                "01 - App Basics",
                "02 - Basic Markdown",
                "03 - Custom Textra Tags",
                "04 - Visual Boards",
                "05 - Productivity Plugins",
                "Templates"
            ]
            for folder in expectedCategories {
                var isDir: ObjCBool = false
                let folderExists = fm.fileExists(atPath: finalURL.appendingPathComponent(folder).path, isDirectory: &isDir)
                check(folderExists && isDir.boolValue, "Missing tutorial category folder: \(folder)")
            }

            let startHereDoc = try manager.readNote(relativePath: "00 - Start Here.md")
            check(startHereDoc.rawText.contains("[[Editing Modes]]"), "Start Here should link tutorial subcategories")

            let canvasRaw = try String(contentsOf: finalURL.appendingPathComponent("04 - Visual Boards/Tutorial Board.canvas"), encoding: .utf8)
            let canvasDoc = JSONCanvasCodec.decode(canvasRaw)
            check(canvasDoc.nodes.count >= 4 && canvasDoc.edges.count >= 2, "Tutorial canvas missing nodes or edges")

            let sketchRaw = try String(contentsOf: finalURL.appendingPathComponent("04 - Visual Boards/Quick Sketch.textrasketch"), encoding: .utf8)
            let sketchDoc = SketchCodec.decode(sketchRaw)
            check(sketchDoc.elements.count >= 4, "Tutorial sketch missing elements")

            let kanbanDoc = try manager.readNote(relativePath: "05 - Productivity Plugins/Tutorial Kanban.md")
            check(KanbanEngine.isKanbanDocument(kanbanDoc.rawText), "Tutorial Kanban should be recognized as Kanban board")

            let flashcardsDoc = try manager.readNote(relativePath: "05 - Productivity Plugins/Flashcards (SM-2).md")
            let cards = SpacedRepetitionEngine.extractCardsFromMarkdown(
                flashcardsDoc.rawText,
                sourcePath: "05 - Productivity Plugins/Flashcards (SM-2).md",
                sourceTitle: "Flashcards (SM-2)"
            )
            check(cards.count >= 4, "Tutorial flashcards should extract at least 4 SM-2 cards, got \(cards.count)")

            let resolvedSecondSubfolder = try TutorialVaultBuilder.resolveTargetDirectory(selectedURL: occupiedParent, fileManager: fm)
            check(resolvedSecondSubfolder.lastPathComponent == "Textra Tutorial 2", "Second tutorial in same parent should suffix Textra Tutorial 2")
        } catch {
            check(false, "TutorialVaultBuilder test threw unexpected error: \(error)")
        }
    }

    static func testNestedListsParseAndSerializeRoundTrip() {
        let md = """
        - Parent A
          - Child A1
            - Deep A1a
          - Child A2
        - Parent B

        1. First Step
          - Sub-bullet under ordered
          1. Nested ordered
        2. Second Step
        """

        let parsed = MarkdownParser.parse(md, syntax: .allEnabled)
        check(parsed.blocks.count == 2, "Expected 2 top-level list blocks, got \(parsed.blocks.count)")

        if case .bulletList(_, let bulletItems, _) = parsed.blocks.first {
            check(bulletItems.count == 2, "Expected 2 top-level bullet items")
            check(bulletItems.first?.children.count == 1, "Expected Parent A to have nested child block")
            if case .bulletList(_, let childItems, _) = bulletItems.first?.children.first {
                check(childItems.count == 2, "Expected 2 child items under Parent A")
                check(childItems.first?.children.count == 1, "Expected Deep A1a nested under Child A1")
            } else {
                check(false, "Expected nested bulletList inside Parent A")
            }
        } else {
            check(false, "Expected first block to be bulletList")
        }

        let serialized = MarkdownSerializer.serialize(parsed, escapePlainText: true)
        let reparsed = MarkdownParser.parse(serialized, syntax: .allEnabled)
        check(reparsed.blocks.count == 2, "Round-trip lost top-level list count")
        if case .bulletList(_, let reBulletItems, _) = reparsed.blocks.first {
            check(reBulletItems.count == 2 && reBulletItems.first?.children.count == 1, "Nested bullet children lost after Simplified round-trip")
        } else {
            check(false, "Round-trip lost bulletList")
        }
        if case .orderedList(_, _, let reOrderedItems, _) = reparsed.blocks.last {
            check(reOrderedItems.count == 2 && reOrderedItems.first?.children.count == 2, "Mixed nested lists under ordered item lost after round-trip")
        } else {
            check(false, "Round-trip lost orderedList")
        }

        let containerDoc = MarkdownDocument(blocks: [
            .details(summary: "Expandable section", isOpen: true, blocks: [.paragraph(inlines: [.text("")], lineNumber: 1)], lineNumber: 1),
            .columns(columns: [
                [.paragraph(inlines: [.text("Left")], lineNumber: 1)],
                [.paragraph(inlines: [.text("")], lineNumber: 1)]
            ], lineNumber: 2),
            .tabs(sections: [
                MarkdownTabSection(title: "Overview", blocks: [.paragraph(inlines: [.text("")], lineNumber: 1)]),
                MarkdownTabSection(title: "Details", blocks: [.paragraph(inlines: [.text("Body")], lineNumber: 1)])
            ], lineNumber: 3),
            .callout(type: "note", title: "Note", foldable: false, defaultCollapsed: false, blocks: [.paragraph(inlines: [.text("")], lineNumber: 1)], lineNumber: 4),
            .blockquote(blocks: [.paragraph(inlines: [.text("")], lineNumber: 1)], lineNumber: 5)
        ])
        let containerSerialized = MarkdownSerializer.serialize(containerDoc, escapePlainText: true)
        let containerReparsed = MarkdownParser.parse(containerSerialized, syntax: .allEnabled)
        check(containerReparsed.blocks.count == 5, "Expected all 5 container blocks to serialize and re-parse cleanly, got \(containerReparsed.blocks.count)")
    }

    static func testMarkdownLinterRulesAndPreservation() {
        let messy = """
        ---
        title: Linter Demo
        tags: [#Swift, ios, #swift, MacOS]
        ---
        ##Bad Heading ##
        First line with trailing spaces   \t
        Hard break preserved  \nNext line
        * Bullet one
        + Bullet two
        * * *

        | Name | Value | Score |
        | :--- | :---: | ---: |
        | Alpha | 10 | 99 |
        | VeryLongIdentifier | 200 | 7 |



        ```swift
        ##NotAHeading
        * keep plus/star   
        ```

        $$
        x = y   +   z
        $$
        """

        let fixedDate = Date(timeIntervalSince1970: 1_780_000_000)
        var settings = LinterSettings()
        settings.updateModifiedTimestamp = true

        let result = MarkdownLinterEngine.lint(messy, settings: settings, referenceDate: fixedDate)
        check(result.didChange, "Linter should detect formatting improvements")
        check(result.appliedRuleCount >= 4, "Expected at least 4 applied lint rules, got \(result.appliedRuleCount)")

        // Frontmatter checks
        check(result.formattedText.contains("tags: [ios, macos, swift]"), "Expected deduplicated lowercase sorted tags in frontmatter, got:\n\(result.formattedText)")
        check(result.formattedText.contains("updated: "), "Expected updated date timestamp in frontmatter")

        // Body rules checks
        check(result.formattedText.contains("## Bad Heading"), "Expected normalized heading without closing hashes")
        check(result.formattedText.contains("- Bullet one"), "Expected * bullet converted to -")
        check(result.formattedText.contains("- Bullet two"), "Expected + bullet converted to -")
        check(result.formattedText.contains("* * *"), "Horizontal rule * * * must not become a bullet")
        check(result.formattedText.contains("Hard break preserved  \nNext line"), "Two-space hard line break should be preserved")
        check(!result.formattedText.contains("\n\n\n"), "Multiple blank lines should collapse to single blank line")
        check(result.formattedText.contains("| VeryLongIdentifier |"), "Table column widths should align cleanly")

        // Protected code & math blocks
        check(result.formattedText.contains("##NotAHeading"), "Heading normalization must not modify code fences")
        check(result.formattedText.contains("* keep plus/star   "), "Trailing whitespace and * inside code fence must stay verbatim")
        check(result.formattedText.contains("x = y   +   z"), "Display math block must stay verbatim")

        // Preserves `#tag` alone on a line
        let tagOnly = "#flashcards\n\nBody text\n"
        let tagLint = MarkdownLinterEngine.lint(tagOnly, settings: LinterSettings())
        check(tagLint.formattedText == tagOnly, "Single `#tag` token must not be turned into `# flashcards` heading")
    }

    static func testWebClipperPureAndTextraEnhancedModes() {
        let html = """
        <!DOCTYPE html>
        <html>
        <head>
            <title>Заголовок статьи — Пример</title>
            <meta name="author" content="Ada Lovelace">
            <meta property="article:published_time" content="2026-11-20">
        </head>
        <body>
            <nav><a href="/home">Home</a><a href="/about">About</a></nav>
            <article>
                <h1>Заголовок статьи</h1>
                <p>Текст с <mark>выделением</mark>, <u>подчёркнутым</u> и <ins>вставленным</ins> текстом, клавишей <kbd>Cmd+K</kbd> и <a href="/docs/guide">ссылкой</a>.</p>
                <div class="markdown-alert-note"><p>Important context inside alert.</p></div>
                <details><summary>Подробности</summary><p>Скрытый блок текста.</p></details>
                <pre><code class="language-swift">let answer = 42</code></pre>
                <img src="/images/diagram.png" alt="Schema">
            </article>
            <footer>Copyright 2026</footer>
            <script>console.log("tracking")</script>
        </body>
        </html>
        """
        let baseURL = URL(string: "https://example.org/posts/article")!

        let pureResult = WebClipperEngine.convert(
            html: html,
            sourceURL: baseURL,
            mode: .pureMarkdown,
            includeFrontmatter: false
        )
        check(pureResult.title == "Заголовок статьи", "Expected UTF-8 Cyrillic title extracted cleanly, got \(pureResult.title)")
        check(!pureResult.markdown.contains("Copyright 2026"), "Footer boilerplate should be stripped")
        check(!pureResult.markdown.contains("console.log"), "Script content should be stripped")
        check(pureResult.markdown.contains("[ссылкой](https://example.org/docs/guide)"), "Relative links should resolve against base URL")
        check(pureResult.markdown.contains("![Schema](https://example.org/images/diagram.png)"), "Relative image URL should resolve against base URL")
        check(pureResult.images.count == 1, "Expected 1 extracted image")
        check(pureResult.markdown.contains("**выделением**") && !pureResult.markdown.contains("==выделением=="), "Pure Markdown mode must avoid ==highlight== syntax")
        check(pureResult.markdown.contains("`Cmd+K`") && !pureResult.markdown.contains("<kbd>"), "Pure Markdown mode must convert <kbd> to inline code")
        check(pureResult.markdown.contains("подчёркнутым") && pureResult.markdown.contains("вставленным") && !pureResult.markdown.contains("<u>"), "Pure Markdown mode must strip <u>/<ins> tags cleanly")
        check(pureResult.markdown.contains("```swift\nlet answer = 42\n```"), "Code block should preserve detected Swift language")

        let enhancedResult = WebClipperEngine.convert(
            html: html,
            sourceURL: baseURL,
            mode: .textraEnhanced,
            includeFrontmatter: true
        )
        check(enhancedResult.markdown.contains("author: \"Ada Lovelace\""), "Enhanced mode with frontmatter should include author")
        check(enhancedResult.markdown.contains("==выделением=="), "Enhanced mode should emit ==highlight==")
        check(enhancedResult.markdown.contains("<u>подчёркнутым</u>") && enhancedResult.markdown.contains("<u>вставленным</u>"), "Enhanced mode should preserve <u> and normalize <ins> to <u>")
        check(enhancedResult.markdown.contains("<kbd>Cmd+K</kbd>"), "Enhanced mode should preserve <kbd>")
        check(enhancedResult.markdown.contains("> [!NOTE]"), "Enhanced mode should convert alert div into Textra callout")
        check(enhancedResult.markdown.contains("<details>\n<summary>Подробности</summary>"), "Enhanced mode should preserve <details><summary>")

        let spaShell = "<html><body><div id=\"root\"></div><script src=\"bundle.js\"></script></body></html>"
        check(WebClipperEngine.looksLikeEmptySPA(html: spaShell), "SPA shell detector should catch empty #root page")

        // Apple DocC <aside class="note"> / <aside class="warning">, tab <button role="tab">, <q>, <samp>, and sidebar aside pruning
        let appleDocHTML = """
        <html><body>
            <aside class="sidebar"><p>On this page TOC</p></aside>
            <main>
                <h1>Swift 6 Mode</h1>
                <aside class="note" data-v-5ed0444c aria-label="note">
                    <p class="label" data-v-5ed0444c>Note</p>
                    <p data-v-5ed0444c>After you upgrade, some upcoming features remain opt-in.</p>
                </aside>
                <aside class="warning">
                    <p class="label">Custom Heads Up</p>
                    <p>Turn on <samp>strict-concurrency</samp> gradually and check <q>sendability</q>.</p>
                </aside>
                <div>
                    <div role="tablist">
                        <button role="tab">Swift</button>
                        <button role="tab">ObjC</button>
                    </div>
                    <div role="tabpanel"><pre><code class="language-swift">let x = 1</code></pre></div>
                    <div role="tabpanel"><pre><code class="language-objc">int x = 1;</code></pre></div>
                </div>
            </main>
        </body></html>
        """
        let docEnhanced = WebClipperEngine.convert(html: appleDocHTML, mode: .textraEnhanced, includeFrontmatter: false)
        check(!docEnhanced.markdown.contains("On this page TOC"), "Sidebar aside should still be pruned")
        check(docEnhanced.markdown.contains("> [!NOTE]\n> After you upgrade, some upcoming features remain opt-in."), "Apple DocC <aside class=\"note\"> should convert to > [!NOTE] without duplicating Note label, got:\n\(docEnhanced.markdown)")
        check(docEnhanced.markdown.contains("> [!WARNING] Custom Heads Up"), "Warning aside should preserve custom callout title")
        check(docEnhanced.markdown.contains("`strict-concurrency`") && docEnhanced.markdown.contains("\"sendability\""), "<samp> and <q> tags should convert cleanly")
        check(docEnhanced.markdown.contains(":::tabs\n@tab Swift") && docEnhanced.markdown.contains("@tab ObjC"), "<button role=\"tab\"> tabs container should convert to :::tabs")

        let docPure = WebClipperEngine.convert(html: appleDocHTML, mode: .pureMarkdown, includeFrontmatter: false)
        check(docPure.markdown.contains("> **Note:**\n> After you upgrade"), "Pure Markdown should format Apple DocC aside note cleanly")
    }

    static func testSemanticRelatedEngineHybridAndVectorStorage() {
        let index = VaultLinkIndex()
        let notes: [String: String] = [
            "ML Intro.md": "# Machine Learning\nNeural networks, backpropagation, and gradient descent optimize deep learning models. #ai #ml",
            "Deep Learning Notes.md": "# Neural Training\nTraining convolutional layers using stochastic optimizer updates and tensor weights. See [[Sourdough Bread]]. #ai",
            "Sourdough Bread.md": "# Sourdough Baking\nMix flour, starter culture, and warm water for slow overnight fermentation. #cooking",
            "Космос.md": "# Освоение космоса\nОрбитальные станции и ракетные двигатели вывели спутники на околоземную орбиту. #наука",
            "Астрономия.md": "# Спутники на орбите\nЗапуск ракеты и космическая навигация на орбитальной высоте. #наука"
        ]
        index.rebuild(from: notes, syntax: .allEnabled)

        var embeddings: [StoredNoteEmbedding] = []
        for (path, raw) in notes {
            let entry = index.entriesByPath[path]!
            let emb = SemanticRelatedEngine.computeEmbedding(
                relativePath: path,
                title: entry.title,
                rawText: raw,
                tags: entry.tags,
                preferContextual: false
            )
            index.upsertEmbedding(emb)
            embeddings.append(emb)
        }

        let fetched = index.fetchAllEmbeddings()
        check(fetched.count == 5, "SQLite note_embeddings should persist all 5 note vectors, got \(fetched.count)")

        let offlineLangs = SemanticRelatedEngine.builtInOfflineLanguages()
        check(!offlineLangs.isEmpty, "Expected built-in offline language list to report device NaturalLanguage capabilities")

        var settings = SemanticSearchSettings()
        settings.minSimilarityThreshold = 0.05

        let mlMatches = SemanticRelatedEngine.findRelatedNotes(
            for: "ML Intro.md",
            embeddings: fetched,
            entriesByPath: index.entriesByPath,
            settings: settings
        )
        check(!mlMatches.isEmpty, "Expected semantic matches for ML Intro")
        check(mlMatches.first?.relativePath == "Deep Learning Notes.md", "Deep Learning Notes should rank above Sourdough Bread, got \(mlMatches.first?.relativePath ?? "nil")")

        let ruMatches = SemanticRelatedEngine.findRelatedNotes(
            for: "Космос.md",
            embeddings: fetched,
            entriesByPath: index.entriesByPath,
            settings: settings
        )
        check(ruMatches.first?.relativePath == "Астрономия.md", "Russian lemma/hybrid search should match Астрономия to Космос, got \(ruMatches.first?.relativePath ?? "nil")")

        // Hide already linked test (ML Intro vs Deep Learning Notes — link ML Intro -> Deep Learning Notes? No, Sourdough is linked from Deep Learning Notes)
        var unlinkedOnly = settings
        unlinkedOnly.hideAlreadyLinkedNotes = true
        let filteredForDeepLearning = SemanticRelatedEngine.findRelatedNotes(
            for: "Deep Learning Notes.md",
            embeddings: fetched,
            entriesByPath: index.entriesByPath,
            settings: unlinkedOnly
        )
        check(!filteredForDeepLearning.contains(where: { $0.relativePath == "Sourdough Bread.md" }), "Already-linked note should be filtered out when hideAlreadyLinkedNotes is true")
    }

    static func testFlashcardsClozeAndImageOcclusionExtraction() {
        let md = """
        #Flashcards

        The powerhouse of the cell is {{c1::mitochondria::organelle}} and ATP stands for {{c2::adenosine triphosphate}}.
        """
        let clozeCards = SpacedRepetitionEngine.extractCardsFromMarkdown(
            md,
            sourcePath: "Biology.md",
            sourceTitle: "Biology",
            deckTag: "flashcards"
        )
        check(clozeCards.count == 2, "Expected 2 Cloze cards for c1 and c2, got \(clozeCards.count)")
        if clozeCards.count == 2 {
            check(clozeCards[0].question.contains("[organelle]") && !clozeCards[0].question.contains("mitochondria"), "Cloze c1 should show hint placeholder")
            check(clozeCards[0].question.contains("adenosine triphosphate"), "Cloze c1 should keep c2 revealed")
            check(clozeCards[1].answer == "adenosine triphosphate", "Cloze c2 answer should equal hidden text")
        }

        let doc = SketchDocument(
            version: 1,
            elements: [
                SketchElement(kind: .occlusion, x: 10, y: 20, width: 100, height: 40, occlusionIndex: 1, occlusionHint: "Hippocampus"),
                SketchElement(kind: .occlusion, x: 50, y: 90, width: 120, height: 35, occlusionIndex: 2, occlusionHint: "Amygdala")
            ],
            backgroundImagePath: "Anatomy/Brain.png",
            backgroundImageWidth: 800,
            backgroundImageHeight: 600,
            occlusionHideAll: true,
            deckTag: "neuro"
        )
        let encoded = SketchCodec.encode(doc)
        let decoded = SketchCodec.decode(encoded)
        check(decoded.backgroundImagePath == "Anatomy/Brain.png", "Sketch backgroundImagePath should round-trip")
        check(decoded.elements.filter { $0.kind == .occlusion }.count == 2, "Occlusion elements should round-trip")

        let occlusionCards = SpacedRepetitionEngine.extractOcclusionCards(from: [
            (relativePath: "Anatomy/Brain Occlusion.textrasketch", title: "Brain Occlusion", document: decoded)
        ])
        check(occlusionCards.count == 2, "Expected 2 Image Occlusion flashcards, got \(occlusionCards.count)")
        check(occlusionCards[0].deckTag == "neuro", "Image Occlusion should inherit sketch deckTag")
        if case .imageOcclusion(let path, _, let idx, let hideAll) = occlusionCards[0].kind {
            check(path == "Anatomy/Brain Occlusion.textrasketch" && idx == 1 && hideAll, "Image Occlusion metadata mismatch")
        } else {
            check(false, "Expected .imageOcclusion FlashcardKind")
        }

        let appended = SpacedRepetitionEngine.appendFlashcard(to: "# Plain Note\n\nBody text.", cardSyntax: "Q :: A")
        check(appended.contains("#flashcards") && appended.contains("Q :: A"), "appendFlashcard should ensure #flashcards tag and append card")
    }

    static func testBlockIDParsingAndBidirectionalPatching() {
        let sourceNote = """
        ---
        title: Project Metrics
        ---

        Intro line untouched.

        Core hypothesis about local search ^para-1

        | Metric | Value |
        | --- | --- |
        | Latency | 12ms |
        | Accuracy | 94% |
        ^metrics-tbl

        - [ ] Ship beta
        - [x] Verify tests
        ^sprint-tasks

        [progress: Release | 40%] ^prog-1

        ```swift
        // Ignored inside code ^inside-code
        ```

        Trailing footer untouched.
        """

        // 1. Inline paragraph extraction & surgical patch
        let paraSlice = BlockEmbedResolver.extractBlock(blockID: "para-1", from: sourceNote)
        check(paraSlice != nil, "Should extract inline ^para-1 slice")
        check(paraSlice?.cleanBlockMarkdown == "Core hypothesis about local search", "Stripped paragraph text mismatch")
        if let patchedPara = BlockEmbedResolver.replaceBlock(
            blockID: "para-1",
            in: sourceNote,
            withNewCleanMarkdown: "Updated hypothesis for semantic sync"
        ) {
            check(patchedPara.contains("Updated hypothesis for semantic sync ^para-1"), "Patched single-line block should retain ^para-1 inline")
            check(patchedPara.contains("Intro line untouched."), "Surrounding intro line must stay intact")
            check(patchedPara.contains("Trailing footer untouched."), "Trailing line must stay intact")
            check(patchedPara.contains("| Accuracy | 94% |"), "Other blocks must remain untouched")
        } else {
            check(false, "replaceBlock failed for ^para-1")
        }

        // 2. Standalone GFM table extraction & replacement
        let tableSlice = BlockEmbedResolver.extractBlock(blockID: "metrics-tbl", from: sourceNote)
        check(tableSlice != nil, "Should extract standalone ^metrics-tbl table")
        if case .table(_, let headers, _, let rows, _) = tableSlice?.parsedBlock {
            check(headers.count == 2 && rows.count == 2, "Extracted table should parse cleanly into 2x2 table AST")
        } else {
            check(false, "Expected .table AST block for ^metrics-tbl")
        }
        let updatedTableMD = "| Metric | Value |\n| --- | --- |\n| Latency | 8ms |\n| Accuracy | 97% |"
        if let patchedTable = BlockEmbedResolver.replaceBlock(
            blockID: "metrics-tbl",
            in: sourceNote,
            withNewCleanMarkdown: updatedTableMD
        ) {
            check(patchedTable.contains("| Latency | 8ms |\n| Accuracy | 97% |\n^metrics-tbl"), "Patched table should keep standalone ^metrics-tbl")
            check(patchedTable.contains("- [ ] Ship beta"), "Subsequent task list should remain unchanged")
        } else {
            check(false, "replaceBlock failed for ^metrics-tbl")
        }

        // 3. Task list extraction & checkbox sync
        let taskSlice = BlockEmbedResolver.extractBlock(blockID: "sprint-tasks", from: sourceNote)
        check(taskSlice != nil, "Should extract ^sprint-tasks block")
        if case .taskList(_, let items, _, _) = taskSlice?.parsedBlock {
            check(items.count == 2 && !items[0].isChecked && items[1].isChecked, "Extracted task list items mismatch")
        } else {
            check(false, "Expected .taskList AST block for ^sprint-tasks")
        }
        if let cleanTasks = taskSlice?.cleanBlockMarkdown {
            let toggledTasks = MarkdownSerializer.togglingTask(atLine: 1, in: cleanTasks)
            if let patchedTasks = BlockEmbedResolver.replaceBlock(
                blockID: "sprint-tasks",
                in: sourceNote,
                withNewCleanMarkdown: toggledTasks
            ) {
                check(patchedTasks.contains("- [x] Ship beta"), "Task toggle patch should mark first task checked")
                check(patchedTasks.contains("^sprint-tasks"), "Standalone ^sprint-tasks ID should persist")
            } else {
                check(false, "replaceBlock failed for ^sprint-tasks")
            }
        }

        // 4. Progress bar extraction & update
        let progSlice = BlockEmbedResolver.extractBlock(blockID: "prog-1", from: sourceNote, syntax: .allEnabled)
        if case .progressBar(_, let label, let pct, _) = progSlice?.parsedBlock {
            check(label == "Release" && Int(pct.rounded()) == 40, "Progress bar slice values mismatch")
        } else {
            check(false, "Expected .progressBar AST block for ^prog-1")
        }
        if let patchedProg = BlockEmbedResolver.replaceBlock(
            blockID: "prog-1",
            in: sourceNote,
            withNewCleanMarkdown: "[progress: Release | 80%]"
        ) {
            check(patchedProg.contains("[progress: Release | 80%] ^prog-1"), "Progress bar patch should keep ^prog-1")
        } else {
            check(false, "replaceBlock failed for ^prog-1")
        }

        // 5. Code block protection & discovery
        check(BlockEmbedResolver.extractBlock(blockID: "inside-code", from: sourceNote) == nil, "^inside-code inside fenced code must be ignored")
        let summaries = BlockEmbedResolver.listBlockIDs(in: sourceNote)
        check(summaries.count == 4, "Expected 4 discoverable block IDs outside code blocks, got \(summaries.count)")

        // 6. ensureBlockID assigns new ID cleanly and reuses existing ID without mutation
        let plainNote = "# Notes\n\nParagraph without an ID.\n"
        let firstEnsure = BlockEmbedResolver.ensureBlockID(atLine: 3, in: plainNote)
        check(!firstEnsure.blockID.isEmpty, "ensureBlockID should assign a non-empty ID")
        check(firstEnsure.updatedMarkdown.contains("Paragraph without an ID. ^\(firstEnsure.blockID)"), "ensureBlockID should append inline ID to single-line paragraph")
        let secondEnsure = BlockEmbedResolver.ensureBlockID(atLine: 3, in: firstEnsure.updatedMarkdown)
        check(secondEnsure.blockID == firstEnsure.blockID && secondEnsure.updatedMarkdown == firstEnsure.updatedMarkdown, "ensureBlockID should reuse existing ID without mutating")

        // 7. Frontmatter / blank line cursor steps forward onto first body block cleanly
        let fmNote = "---\ntitle: Spec\n---\n\nFirst body paragraph.\n"
        let fmEnsure = BlockEmbedResolver.ensureBlockID(atLine: 1, in: fmNote)
        check(fmEnsure.updatedMarkdown.contains("First body paragraph. ^\(fmEnsure.blockID)"), "ensureBlockID from line 1 should attach ID to first body block, not frontmatter")

        // 8. Simplified Mode serialization (`escapePlainText: true`) must NOT escape ^block-id tokens
        let parsedSource = MarkdownParser.parse(sourceNote, syntax: .allEnabled)
        let roundTripEscaped = MarkdownSerializer.serialize(parsedSource, escapePlainText: true)
        check(roundTripEscaped.contains("^para-1") && !roundTripEscaped.contains("\\^para-1"), "Simplified serialization must keep inline ^para-1 unescaped")
        check(roundTripEscaped.contains("^metrics-tbl") && !roundTripEscaped.contains("\\^metrics-tbl"), "Simplified serialization must keep standalone ^metrics-tbl unescaped")

        // 9. Display stripping, clean heading outlines, superscript safety, and HTML export anchors for ^btcgbc
        let btcNote = """
        ## Section Title ^btcgbc

        **Important** ^boldid

        Plain line
        ^softid

        E = mc^2^ stays intact.

        Solo anchor line
        ^solo12
        """
        let btcDoc = MarkdownParser.parse(btcNote, syntax: .allEnabled)
        check(btcDoc.headings.first?.title == "Section Title", "Heading outline should strip trailing ^btcgbc from title")
        check(btcDoc.headings.first?.anchor == "section-title", "Heading anchor should exclude ^btcgbc")
        check(MarkdownSerializer.serialize(btcDoc, escapePlainText: true).contains("## Section Title ^btcgbc"), "Heading round-trip must preserve ^btcgbc")

        let boldStripped = BlockEmbedResolver.extractTrailingBlockID(from: [.bold([.text("Important")]), .text(" ^boldid")])
        check(boldStripped.blockID == "boldid" && MarkdownInline.plainText(from: boldStripped.inlines) == "Important", "Bold trailing ^boldid should strip cleanly")

        let softStripped = BlockEmbedResolver.extractTrailingBlockID(from: [.text("Plain line"), .softBreak, .text("^softid")])
        check(softStripped.blockID == "softid" && MarkdownInline.plainText(from: softStripped.inlines) == "Plain line", "Soft-break trailing ^softid should strip cleanly")

        let supSafe = BlockEmbedResolver.extractTrailingBlockID(from: [.text("E = mc"), .superscript([.text("2")]), .text(" stays intact.")])
        check(supSafe.blockID == nil, "Superscripts must never be misidentified as trailing block IDs")
        check(BlockEmbedResolver.standaloneBlockID(from: [.text("^btcgbc")]) == "btcgbc", "Standalone ^btcgbc paragraph should be detected")

        let exportedHTML = NoteHTMLExporter.exportHTML(
            title: "BTC Test",
            rawMarkdown: btcNote,
            relativePath: "BTC Test.md",
            options: NoteExportOptions(themeMode: .lightPrint),
            syntaxSettings: .allEnabled
        )
        check(!exportedHTML.contains(">^btcgbc<") && exportedHTML.contains("id=\"btcgbc\""), "HTML export must emit id=\"btcgbc\" instead of visible ^btcgbc")
        check(!exportedHTML.contains("^solo12") && exportedHTML.contains("id=\"solo12\""), "HTML export must convert standalone ^solo12 into an anchor")
    }

    static func testVaultVisibilityRulesAndHiding() {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("textra_visibility_test_\(UUID().uuidString)", isDirectory: true)
        let vaultA = tempRoot.appendingPathComponent("VaultA", isDirectory: true)
        let vaultB = tempRoot.appendingPathComponent("VaultB", isDirectory: true)
        let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("SettingsJSON", isDirectory: true)
        defer { try? fm.removeItem(at: tempRoot) }

        do {
            try fm.createDirectory(at: vaultA.appendingPathComponent("Archive", isDirectory: true), withIntermediateDirectories: true)
            try fm.createDirectory(at: vaultA.appendingPathComponent("Projects", isDirectory: true), withIntermediateDirectories: true)
            try fm.createDirectory(at: vaultB.appendingPathComponent("Archive", isDirectory: true), withIntermediateDirectories: true)
            try "# Keep Me\nHello".write(to: vaultA.appendingPathComponent("Keep.md"), atomically: true, encoding: .utf8)
            try "# Global Secret\nTemp".write(to: vaultA.appendingPathComponent("temp_notes.tmp.md"), atomically: true, encoding: .utf8)
            try "# Archive Note\nHidden folder child".write(to: vaultA.appendingPathComponent("Archive/Old.md"), atomically: true, encoding: .utf8)
            try "# Archive File\nSame name as folder rule".write(to: vaultA.appendingPathComponent("Archive.md"), atomically: true, encoding: .utf8)
            try "# Secret Draft\nManual hide".write(to: vaultA.appendingPathComponent("Projects/ManualSecret.md"), atomically: true, encoding: .utf8)
            try "# Visible Project\nActive".write(to: vaultA.appendingPathComponent("Projects/Alpha.md"), atomically: true, encoding: .utf8)
            try "# Vault B Note".write(to: vaultB.appendingPathComponent("KeepB.md"), atomically: true, encoding: .utf8)
            try "# Vault B Archive".write(to: vaultB.appendingPathComponent("Archive/InsideB.md"), atomically: true, encoding: .utf8)
        } catch {
            check(false, "Failed to create temporary visibility test fixtures: \(error)")
            return
        }

        let suiteName = "textra.visibility.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let settings = AppSettings(defaults: defaults, storageDirectoryOverride: storageDir)
        let manager = VaultManager(defaults: defaults, fileManager: fm, cacheDirectoryOverride: cacheDir)

        do {
            try manager.openVault(at: vaultA, syntax: .allEnabled)
        } catch {
            check(false, "Failed to open VaultA: \(error)")
            return
        }

        guard let vaultAID = manager.activeVault?.id.uuidString else {
            check(false, "Expected activeVault ID for VaultA")
            return
        }

        // Global Regex rule (files only): matches `.tmp\.md$`
        settings.addGlobalHideRule(VaultAutoHideRule(pattern: "\\.tmp\\.md$", scope: .filesOnly, isRegex: true))
        // Per-vault rule (folders only): matches `Archive` — should hide folder `Archive/` but NOT file `Archive.md`
        settings.addVaultHideRule(VaultAutoHideRule(pattern: "Archive", scope: .foldersOnly, isRegex: false), forVaultID: vaultAID)
        // Invalid regex rule should be tolerated gracefully without crashing or hiding anything
        settings.addGlobalHideRule(VaultAutoHideRule(pattern: "[unclosed", scope: .both, isRegex: true))
        check(!VaultVisibilityMatcher.isValidRegex("[unclosed"), "Invalid regex must be flagged")
        check(VaultVisibilityMatcher.isValidRegex("\\.tmp\\.md$"), "Valid regex must pass check")
        // Manual per-source blacklist item
        settings.hideManually(relativePath: "Projects/ManualSecret.md", inVaultID: vaultAID)

        // Reload settings from disk JSON to verify persistence outside UserDefaults
        let reloadedSettings = AppSettings(defaults: defaults, storageDirectoryOverride: storageDir)
        check(reloadedSettings.vaultVisibilityConfig == settings.vaultVisibilityConfig, "Visibility config must persist cleanly via external JSON")

        manager.visibilityConfig = reloadedSettings.vaultVisibilityConfig
        manager.refreshTreeAndIndex(syntax: .allEnabled)

        let indexedPaths = Set(manager.linkIndex.entriesByPath.keys)
        check(indexedPaths.contains("Keep.md"), "Visible root note Keep.md should be indexed")
        check(indexedPaths.contains("Archive.md"), "Folders-only 'Archive' rule must NOT hide Archive.md file")
        check(indexedPaths.contains("Projects/Alpha.md"), "Visible child Projects/Alpha.md should be indexed")
        check(!indexedPaths.contains("temp_notes.tmp.md"), "Global Regex file rule must exclude temp_notes.tmp.md")
        check(!indexedPaths.contains("Archive/Old.md"), "Folders-only 'Archive' rule must exclude Archive/ subtree")
        check(!indexedPaths.contains("Projects/ManualSecret.md"), "Manual blacklist must exclude Projects/ManualSecret.md")

        let hiddenByPath = Dictionary(uniqueKeysWithValues: manager.hiddenItems.map { ($0.relativePath, $0) })
        check(hiddenByPath["temp_notes.tmp.md"]?.category == .globalAutoRule, "temp_notes.tmp.md must be categorized under Global Auto-Hide Rules")
        check(hiddenByPath["Archive"]?.category == .vaultAutoRule && hiddenByPath["Archive"]?.kind == .folder, "Archive folder must be categorized under Source Auto-Hide Rules")
        check(hiddenByPath["Projects/ManualSecret.md"]?.category == .manualBlacklist, "Projects/ManualSecret.md must be categorized under Manually Hidden")

        // Unhide manual item and verify restoration
        settings.unhideManually(relativePath: "Projects/ManualSecret.md", inVaultID: vaultAID)
        manager.visibilityConfig = settings.vaultVisibilityConfig
        manager.refreshTreeAndIndex(syntax: .allEnabled)
        check(manager.linkIndex.entriesByPath.keys.contains("Projects/ManualSecret.md"), "Unhiding manual item must restore it in index and tree")

        // Switch to VaultB: global rule stays active, VaultA's local Archive rule must NOT apply
        do {
            try manager.openVault(at: vaultB, syntax: .allEnabled)
            check(manager.linkIndex.entriesByPath.keys.contains("Archive/InsideB.md"), "Per-source rule from VaultA must not hide Archive/ in VaultB")
        } catch {
            check(false, "Failed to open VaultB: \(error)")
        }
    }

    static func testDetailsAndHTMLTagsPluginGating() {
        let fm = FileManager.default
        let storageDir = fm.temporaryDirectory.appendingPathComponent("textra-html-plugin-\(UUID().uuidString)", isDirectory: true)
        let suiteName = "textra.htmlplugin.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let settings = AppSettings(defaults: defaults, storageDirectoryOverride: storageDir)
        check(settings.isPluginEnabled(.detailsMarkdown), "Details & HTML Tags plugin should be enabled by default")
        check(settings.syntaxExtensions.allowsDetailsBlocks, "Details blocks should be allowed when plugin is enabled")
        check(settings.syntaxExtensions.allowsKeyboardTags, "Keyboard tags should be allowed when plugin is enabled")
        check(settings.syntaxExtensions.allowsUnderlineTags, "Underline tags should be allowed when plugin is enabled")

        let sampleMarkdown = """
        Press <kbd>Cmd+K</kbd> to open <u>underlined **bold**</u> and <ins>inserted</ins>.

        <details>
        <summary>More</summary>
        Hidden text
        </details>
        """

        // Enabled via plugin -> parses .keyboard inline, .underline inline, and .details block
        let docEnabled = MarkdownParser.parseCached(sampleMarkdown, syntax: settings.syntaxExtensions)
        let hasKbdEnabled = docEnabled.blocks.contains { block in
            if case .paragraph(_, let inlines, _) = block {
                return inlines.contains { if case .keyboard = $0 { return true }; return false }
            }
            return false
        }
        let underlineCountEnabled: Int = docEnabled.blocks.reduce(0) { acc, block in
            guard case .paragraph(_, let inlines, _) = block else { return acc }
            return acc + inlines.filter { if case .underline = $0 { return true }; return false }.count
        }
        let hasDetailsEnabled = docEnabled.blocks.contains {
            if case .details = $0 { return true }
            return false
        }
        check(hasKbdEnabled, "Enabled Details & HTML Tags plugin must parse <kbd> inline token")
        check(underlineCountEnabled == 2, "Enabled Details & HTML Tags plugin must parse both <u> and <ins> inline tokens")
        check(hasDetailsEnabled, "Enabled Details & HTML Tags plugin must parse <details> block")
        let serializedUnderline = MarkdownSerializer.serialize(docEnabled)
        check(serializedUnderline.contains("<u>underlined **bold**</u>") && serializedUnderline.contains("<u>inserted</u>"), "Serializer must round-trip underline nodes as <u>...</u>")
        let exportedUnderlineHTML = NoteHTMLExporter.exportHTML(
            title: "Underline",
            rawMarkdown: sampleMarkdown,
            relativePath: "Underline.md",
            options: NoteExportOptions(themeMode: .lightPrint),
            syntaxSettings: settings.syntaxExtensions
        )
        check(exportedUnderlineHTML.contains("<u>underlined <strong>bold</strong></u>"), "HTML export must render nested bold inside <u>")

        // Disable Details & HTML Tags plugin -> cache key invalidates and all HTML tags become plain text
        settings.setPlugin(.detailsMarkdown, enabled: false)
        check(!settings.syntaxExtensions.htmlTagsPluginEnabled, "Disabling .detailsMarkdown plugin must sync htmlTagsPluginEnabled")
        check(!settings.syntaxExtensions.allowsDetailsBlocks, "Disabling plugin must block <details>")
        check(!settings.syntaxExtensions.allowsKeyboardTags, "Disabling plugin must block <kbd>")
        check(!settings.syntaxExtensions.allowsUnderlineTags, "Disabling plugin must block <u>")

        let docPluginDisabled = MarkdownParser.parseCached(sampleMarkdown, syntax: settings.syntaxExtensions)
        let hasKbdPluginDisabled = docPluginDisabled.blocks.contains { block in
            if case .paragraph(_, let inlines, _) = block {
                return inlines.contains { if case .keyboard = $0 { return true }; return false }
            }
            return false
        }
        let hasUnderlinePluginDisabled = docPluginDisabled.blocks.contains { block in
            if case .paragraph(_, let inlines, _) = block {
                return inlines.contains { if case .underline = $0 { return true }; return false }
            }
            return false
        }
        let hasDetailsPluginDisabled = docPluginDisabled.blocks.contains {
            if case .details = $0 { return true }
            return false
        }
        check(!hasKbdPluginDisabled, "Disabled plugin must stop parsing <kbd> tokens even in cache")
        check(!hasUnderlinePluginDisabled, "Disabled plugin must stop parsing <u> tokens even in cache")
        check(!hasDetailsPluginDisabled, "Disabled plugin must stop parsing <details> blocks even in cache")

        // Re-enable plugin, toggle underlineTags off individually -> cache invalidates only for underline
        settings.setPlugin(.detailsMarkdown, enabled: true)
        settings.syntaxExtensions.underlineTags = false
        check(!settings.syntaxExtensions.allowsUnderlineTags, "underlineTags=false must block <u> even when plugin is enabled")
        let docUnderlineOff = MarkdownParser.parseCached(sampleMarkdown, syntax: settings.syntaxExtensions)
        let hasUnderlineSubOff = docUnderlineOff.blocks.contains { block in
            if case .paragraph(_, let inlines, _) = block {
                return inlines.contains { if case .underline = $0 { return true }; return false }
            }
            return false
        }
        check(!hasUnderlineSubOff, "Disabling underlineTags sub-toggle must bypass cached AST with .underline")
        settings.syntaxExtensions.underlineTags = true

        // Disable proprietary extended syntax -> HTML tags remain allowed via plugin
        settings.disableAllExtendedSyntax()
        check(settings.syntaxExtensions.allowsDetailsBlocks, "Disabling Textra extended syntax must keep <details> active via plugin")
        check(settings.syntaxExtensions.allowsKeyboardTags, "Disabling Textra extended syntax must keep <kbd> active via plugin")
        check(settings.syntaxExtensions.allowsUnderlineTags, "Disabling Textra extended syntax must keep <u> active via plugin")

        // Decode legacy JSON payload lacking htmlTagsPluginEnabled and underlineTags keys
        let legacyJSON = Data(#"{"isEnabled":true,"coloredHighlights":true,"superSubScript":true,"keyboardTags":true,"detailsBlocks":false,"multiColumnBlocks":true,"interactiveWidgets":true}"#.utf8)
        let decodedLegacy = try? JSONDecoder().decode(SyntaxExtensionSettings.self, from: legacyJSON)
        check(decodedLegacy?.htmlTagsPluginEnabled == true, "Missing htmlTagsPluginEnabled key must default to true on decode")
        check(decodedLegacy?.underlineTags == true, "Missing underlineTags key must default to true on decode")
        check(decodedLegacy?.allowsDetailsBlocks == false, "Decoded detailsBlocks:false must be respected")
        check(decodedLegacy?.allowsKeyboardTags == true, "Decoded keyboardTags:true must be respected")
        check(decodedLegacy?.allowsUnderlineTags == true, "Decoded underlineTags:true must be respected")
    }

    // MARK: - MCP Bridge & AI Recovery Suites

    private final class AsyncBox<T>: @unchecked Sendable {
        var value: T?
    }

    private static func runAsyncSync<T: Sendable>(_ operation: @escaping @Sendable () async -> T) -> T {
        let box = AsyncBox<T>()
        let sem = DispatchSemaphore(value: 0)
        Task.detached {
            box.value = await operation()
            sem.signal()
        }
        sem.wait()
        return box.value!
    }

    static func testAIRecoverySnapshotsAndOriginTagging() {
        let fm = FileManager.default
        let cacheDir = fm.temporaryDirectory.appendingPathComponent("textra-ai-recovery-\(UUID().uuidString)", isDirectory: true)
        let store = FileRecoveryStore(baseCacheDirectory: cacheDir, fileManager: fm, minimumAutoInterval: 90, maxSnapshotsPerNote: 3)
        let vaultID = UUID()

        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        let userSnap = store.captureSnapshotIfNeeded(vaultID: vaultID, relativePath: "Note.md", content: "v1 user", force: true, now: t0)
        check(userSnap?.origin == .user && userSnap?.action == .modified && userSnap?.label == nil, "Default snapshot must have user origin")

        let aiMod = store.captureSnapshotIfNeeded(
            vaultID: vaultID,
            relativePath: "Note.md",
            content: "v1 user",
            force: true,
            now: t0,
            origin: .ai,
            action: .modified,
            label: "MCP · update_note"
        )
        check(aiMod != nil && aiMod?.origin == .ai && aiMod?.label == "MCP · update_note", "AI snapshot must capture even in same millisecond with identical content when forced")

        _ = store.captureSnapshotIfNeeded(
            vaultID: vaultID,
            relativePath: "Boards/Arch.canvas",
            content: "{\"nodes\":[],\"edges\":[]}",
            force: true,
            now: t0.addingTimeInterval(2),
            origin: .ai,
            action: .created,
            label: "MCP · edit_canvas"
        )

        let aiPaths = store.pathsWithAISnapshots(vaultID: vaultID)
        check(aiPaths.contains("Note.md") && aiPaths.contains("Boards/Arch.canvas"), "AI snapshot path set must cover .md and .canvas")

        let aiList = store.listAISnapshots(vaultID: vaultID)
        check(aiList.count == 2 && aiList.first?.relativePath == "Boards/Arch.canvas" && aiList.first?.action == .created, "listAISnapshots must sort newest-first and retain AI metadata")

        // Verify pruning cleans up older snapshots and sidecar meta files without crash
        _ = store.captureSnapshotIfNeeded(vaultID: vaultID, relativePath: "Note.md", content: "v2", force: true, now: t0.addingTimeInterval(3))
        _ = store.captureSnapshotIfNeeded(vaultID: vaultID, relativePath: "Note.md", content: "v3", force: true, now: t0.addingTimeInterval(4))
        check(store.listSnapshots(vaultID: vaultID, relativePath: "Note.md").count == 3, "Pruning must keep at most maxSnapshotsPerNote snapshots")
    }

    static func testMCPHTTPCodecAndSecurityHeaders() {
        // Golden Claude/Streamable HTTP POST request with absent Origin
        let bodyStr = #"{"jsonrpc":"2.0","id":1,"method":"ping"}"#
        let rawValid = "POST /mcp HTTP/1.1\r\nHost: localhost:27124\r\nAccept: application/json, text/event-stream\r\nAuthorization: Bearer txmcp_secret123\r\nContent-Type: application/json\r\nContent-Length: \(bodyStr.utf8.count)\r\n\r\n\(bodyStr)"
        switch MCPHTTPCodec.parseRequest(from: Data(rawValid.utf8)) {
        case .complete(let req, let consumed):
            check(req.method == "POST" && req.path == "/mcp", "Parsed method and path must match")
            check(consumed == rawValid.utf8.count, "Consumed byte count must match full frame")
            check(MCPHTTPCodec.isAllowedLoopbackHost(req.header("host"), expectedPort: 27124), "localhost:<port> Host must be accepted")
            check(MCPHTTPCodec.isAllowedLoopbackHost("127.0.0.1:27124", expectedPort: 27124), "127.0.0.1:<port> Host must be accepted")
            check(!MCPHTTPCodec.isAllowedLoopbackHost("evil.com:27124", expectedPort: 27124), "Non-loopback Host must be rejected")
            check(MCPHTTPCodec.isAllowedOrigin(req.header("origin")), "Missing Origin header must be permitted for CLI/desktop MCP clients")
            check(MCPHTTPCodec.isAllowedOrigin("http://127.0.0.1:3000"), "Loopback Origin must be permitted")
            check(!MCPHTTPCodec.isAllowedOrigin("https://attacker.example"), "External browser Origin must be rejected")
            check(MCPHTTPCodec.acceptsJSONResponse(req.header("accept")), "Streamable HTTP Accept with SSE + JSON must be accepted")
            check(MCPHTTPCodec.extractBearerToken(from: req.header("authorization")) == "txmcp_secret123", "Bearer token extraction must work")
        default:
            check(false, "Expected valid HTTP frame to parse completely")
        }

        // Fuzzing: truncated body -> incomplete
        let truncated = "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:27124\r\nContent-Length: 50\r\n\r\n{\"jsonrpc\":\"2.0\""
        if case .incomplete = MCPHTTPCodec.parseRequest(from: Data(truncated.utf8)) {
            check(true, "Truncated body must report .incomplete")
        } else {
            check(false, "Expected .incomplete for truncated HTTP body")
        }

        // Fuzzing: two pipelined requests in one buffer -> consumedBytes equals first frame only
        let doubleBuffer = Data((rawValid + rawValid).utf8)
        if case .complete(_, let consumedFirst) = MCPHTTPCodec.parseRequest(from: doubleBuffer) {
            check(consumedFirst == rawValid.utf8.count, "Pipelined buffer must consume strictly the first frame")
        } else {
            check(false, "Expected first pipelined frame to parse")
        }

        // Fuzzing: negative Content-Length -> 400 invalid
        let badLen = "POST /mcp HTTP/1.1\r\nHost: 127.0.0.1:27124\r\nContent-Length: -5\r\n\r\n"
        if case .invalid(let code, _) = MCPHTTPCodec.parseRequest(from: Data(badLen.utf8)) {
            check(code == 400, "Negative Content-Length must fail with 400")
        } else {
            check(false, "Expected invalid result for negative Content-Length")
        }

        // Constant-time token check
        check(MCPTokenGenerator.constantTimeEquals("abc123", "abc123"), "Identical tokens must match")
        check(!MCPTokenGenerator.constantTimeEquals("abc123", "abc124"), "Mismatched tokens must fail")
        check(!MCPTokenGenerator.constantTimeEquals("", ""), "Empty tokens must fail")
    }

    static func testMCPPathGuardAndVisibilityEnforcement() {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("textra-mcp-guard-\(UUID().uuidString)", isDirectory: true)
        try? fm.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        var visibility = VaultVisibilityConfig()
        visibility.globalAutoRules.append(VaultAutoHideRule(pattern: "Secret", scope: .foldersOnly, isRegex: false))

        var mcpSettings = MCPBridgeSettings()
        mcpSettings.blockedFolderPrefixes = ["Private"]
        mcpSettings.allowedWriteFolderPrefixes = ["Inbox", "Clippings"]

        // Traversal & absolute path rejection
        if case .failure = MCPPathGuard.validateRelativePath("../etc/passwd", isWrite: false, vaultRootURL: tempRoot, vaultID: "v1", visibilityConfig: visibility, mcpSettings: mcpSettings) {
            check(true, "Path traversal must be rejected")
        } else {
            check(false, "Expected failure for traversal")
        }

        // Vault hidden rule rejection
        if case .failure(.hiddenByVaultRules) = MCPPathGuard.validateRelativePath("Secret/Plans.md", isWrite: false, vaultRootURL: tempRoot, vaultID: "v1", visibilityConfig: visibility, mcpSettings: mcpSettings) {
            check(true, "Vault hidden folder rule must block MCP reads")
        } else {
            check(false, "Expected hiddenByVaultRules error")
        }

        // MCP blocked folder rejection
        if case .failure(.blockedByMCPScope) = MCPPathGuard.validateRelativePath("Private/Diary.md", isWrite: false, vaultRootURL: tempRoot, vaultID: "v1", visibilityConfig: visibility, mcpSettings: mcpSettings) {
            check(true, "MCP blocked folder must reject access")
        } else {
            check(false, "Expected blockedByMCPScope error")
        }

        // Write allowlist enforcement
        if case .failure(.outsideAllowedWriteFolders) = MCPPathGuard.validateRelativePath("Projects/Alpha.md", isWrite: true, vaultRootURL: tempRoot, vaultID: "v1", visibilityConfig: visibility, mcpSettings: mcpSettings) {
            check(true, "Write outside allowedWriteFolderPrefixes must fail")
        } else {
            check(false, "Expected outsideAllowedWriteFolders error")
        }
        if case .success = MCPPathGuard.validateRelativePath("Inbox/NewNote.md", isWrite: true, vaultRootURL: tempRoot, vaultID: "v1", visibilityConfig: visibility, mcpSettings: mcpSettings) {
            check(true, "Write inside allowedWriteFolderPrefixes must succeed")
        } else {
            check(false, "Expected success inside Inbox/")
        }

        // SSRF URL validation (schemes, localhost, RFC1918, CGNAT, link-local, IPv6 loopback/ULA/v4-mapped)
        let ssrfBlocked = [
            "file:///etc/passwd",
            "http://localhost/admin",
            "https://127.0.0.1:8080/mcp",
            "http://10.0.0.1/internal",
            "http://172.16.5.4/metadata",
            "http://192.168.1.1/router",
            "http://169.254.169.254/latest/meta-data/",
            "http://100.64.0.1/cgnat",
            "http://printer.local/status",
            "http://[::1]:8000/",
            "http://[fe80::1]/",
            "http://[fc00::1]/",
            "http://[::ffff:127.0.0.1]/"
        ]
        for raw in ssrfBlocked {
            let url = URL(string: raw)!
            if case .failure = MCPPathGuard.validatePublicWebURL(url) {
                check(true, "SSRF guard blocked \(raw)")
            } else {
                check(false, "SSRF guard FAILED to block \(raw)")
            }
        }
        if case .success = MCPPathGuard.validatePublicWebURL(URL(string: "https://93.184.216.34/docs")!) {
            check(true, "Public routable IPv4 URL must pass SSRF check")
        } else {
            check(false, "Expected public IPv4 URL to pass SSRF check")
        }
    }

    static func testMCPProtocolToolsAndPermissions() {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("textra-mcp-proto-\(UUID().uuidString)", isDirectory: true)
        let vaultDir = tempRoot.appendingPathComponent("Vault", isDirectory: true)
        let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("Storage", isDirectory: true)
        try? fm.createDirectory(at: vaultDir, withIntermediateDirectories: true)
        try? fm.createDirectory(at: vaultDir.appendingPathComponent("Templates", isDirectory: true), withIntermediateDirectories: true)

        try? "# Welcome\n\nImportant paragraph about Swift concurrency. ^intro-block\n\n- [ ] Ship MCP bridge ⏫\n\nSee [[Project Alpha]].\n#swift\n".write(
            to: vaultDir.appendingPathComponent("Welcome.md"),
            atomically: true,
            encoding: .utf8
        )
        try? "---\nstatus: active\npriority: 1\n---\n# Project Alpha\n\nstatus:: active\nOwner:: Alice\n".write(
            to: vaultDir.appendingPathComponent("Project Alpha.md"),
            atomically: true,
            encoding: .utf8
        )
        try? "# <% tp.file.title %>\n\nTopic: <% tp.system.prompt(\"Topic\", \"General\") %>\nMeeting: <% tp.system.prompt(\"Meeting Topic\", \"Weekly Sync\") %>\nLead: <% tp.system.prompt(\"Lead\", \"gool\") %>\nDate: <% tp.date.now(\"yyyy-MM-dd\") %>\n".write(
            to: vaultDir.appendingPathComponent("Templates/Meeting.md"),
            atomically: true,
            encoding: .utf8
        )
        try? "# Heading Test\n\n## Overview\nInitial body.\n## Tasks\n- [ ] Task A\n".write(
            to: vaultDir.appendingPathComponent("HeadingNote.md"),
            atomically: true,
            encoding: .utf8
        )

        let suiteName = "textra.mcpproto.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let settings = AppSettings(defaults: defaults, storageDirectoryOverride: storageDir)
        settings.setPlugin(.mcpBridge, enabled: true)
        settings.setPlugin(.webClipper, enabled: true)
        settings.mcpBridgeSettings.permissionMode = .readOnly

        let manager = VaultManager(defaults: defaults, fileManager: fm, cacheDirectoryOverride: cacheDir)
        do {
            try manager.openVault(at: vaultDir, syntax: settings.syntaxExtensions)
        } catch {
            check(false, "Failed to open test vault: \(error)")
            return
        }

        let adapter = CoreMCPVaultAdapter(appSettings: settings, vaultManager: manager)
        var flushedPaths: [String] = []
        adapter.flushHandler = { path in flushedPaths.append(path) }
        let handler = MCPProtocolHandler(adapter: adapter)

        func callJSON(_ json: String) -> MCPJSONValue? {
            let outcome = runAsyncSync {
                await handler.handleHTTPBody(Data(json.utf8))
            }
            guard case .jsonResponse(_, let data) = outcome else { return nil }
            return try? JSONDecoder().decode(MCPJSONValue.self, from: data)
        }

        // 1. Golden initialize request (Claude Desktop 2025-03-26)
        let initResp = callJSON(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{},"clientInfo":{"name":"Claude","version":"1.0"}}}"#)
        check(initResp?["result"]?["protocolVersion"]?.stringValue == "2025-03-26", "initialize must negotiate protocolVersion 2025-03-26")

        // 2. Notification returns 202 Accepted
        let notifOutcome = runAsyncSync {
            await handler.handleHTTPBody(Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8))
        }
        check(notifOutcome == .acceptedNotification, "notifications/initialized must return acceptedNotification (202)")

        // 3. Read-Only tools/list excludes mutating tools
        let listRO = callJSON(#"{"jsonrpc":"2.0","id":2,"method":"tools/list"}"#)
        let roNames = Set((listRO?["result"]?["tools"]?.arrayValue ?? []).compactMap { $0["name"]?.stringValue })
        check(roNames.contains("search_notes") && roNames.contains("semantic_search") && roNames.contains("get_recent_changes"), "Read-Only tools must be visible")
        check(!roNames.contains("create_note") && !roNames.contains("update_note") && !roNames.contains("trash_file"), "Write tools must be hidden in Read-Only mode")

        // 4. Attempting create_note in Read-Only returns tool error
        let deniedCreate = callJSON(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"create_note","arguments":{"title":"Blocked"}}}"#)
        check(deniedCreate?["result"]?["isError"]?.boolValue == true, "create_note must be denied in Read-Only mode")

        // 5. Read-Only searches, Dataview, RAG, Resources
        let searchResp = callJSON(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","arguments":{},"params":{"name":"search_notes","arguments":{"query":"concurrency"}}}"#)
        let searchText = searchResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(searchText.contains("Welcome.md"), "search_notes must find Welcome.md via FTS5")

        let dvResp = callJSON(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"run_dataview_query","arguments":{"query":"TABLE status, Owner"}}}"#)
        let dvText = dvResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(dvText.contains("Project Alpha.md") && dvText.contains("Alice"), "run_dataview_query must return table rows")

        // Single-line Dataview query with FROM, WHERE, SORT, LIMIT (also respects quoted keywords inside WHERE)
        let parsedSingle = DataviewEngine.parseQuery(#"TABLE status, priority FROM Projects WHERE status = "FROM home" SORT priority DESC LIMIT 5"#)
        check(parsedSingle?.fromClause == "Projects", "Single-line Dataview FROM clause must parse")
        check(parsedSingle?.whereClause == #"status = "FROM home""#, "Quoted keyword inside WHERE must not split")
        check(parsedSingle?.sortField == "priority" && parsedSingle?.sortDescending == true, "Single-line Dataview SORT clause must parse")
        check(parsedSingle?.limit == 5, "Single-line Dataview LIMIT clause must parse")

        let dvSingleResp = callJSON(#"{"jsonrpc":"2.0","id":51,"method":"tools/call","params":{"name":"run_dataview_query","arguments":{"query":"TABLE status, Owner FROM \"\" WHERE status = \"active\" SORT Owner DESC LIMIT 1"}}}"#)
        let dvSingleText = dvSingleResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(dvSingleText.contains("Project Alpha.md") && dvSingleText.contains("Alice") && dvSingleText.contains("\"Note\"") && !dvSingleText.contains("Owner FROM"), "Single-line Dataview query must split FROM/WHERE/SORT/LIMIT cleanly out of headers")

        let semResp = callJSON(#"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"semantic_search","arguments":{"query":"Swift concurrency"}}}"#)
        let semText = semResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(semText.contains("Welcome.md"), "semantic_search must rank conceptually matching note")

        let resResp = callJSON(#"{"jsonrpc":"2.0","id":7,"method":"resources/list"}"#)
        check((resResp?["result"]?["resources"]?.arrayValue?.count ?? 0) >= 2, "resources/list must enumerate visible vault files")

        // 6. Upgrade to Read + Create & Append -> create_periodic_note, create_note_from_template, set_bookmark, edit_canvas, edit_sketch, clip_web_page
        settings.mcpBridgeSettings.permissionMode = .readAppendCreate

        let dailyResp = callJSON(#"{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"create_periodic_note","arguments":{"granularity":"daily","date":"2026-12-06","append_content":"- Reviewed MCP plan"}}}"#)
        check(dailyResp?["result"]?["isError"]?.boolValue != true, "create_periodic_note must succeed")
        let dailyText = dailyResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(dailyText.contains("Daily Notes/2026-12-06.md"), "Daily note must be created in Daily Notes folder")

        let tplResp = callJSON(#"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"create_note_from_template","arguments":{"title":"Sync Review","template_path":"Templates/Meeting.md","variables":{"Topic":"MCP Bridge","Meeting Topic":"MCP Bridge QA","lead":"Antigravity"}}}}"#)
        check(tplResp?["result"]?["isError"]?.boolValue != true, "create_note_from_template must succeed")
        let renderedNote = (try? manager.readNote(relativePath: "Sync Review.md").rawText) ?? ""
        check(renderedNote.contains("Topic: MCP Bridge") && renderedNote.contains("Meeting: MCP Bridge QA") && renderedNote.contains("Lead: Antigravity"), "Templater prompts with spaces and case/delimiter variants must all substitute")

        let appendHeadingResp = callJSON(#"{"jsonrpc":"2.0","id":91,"method":"tools/call","params":{"name":"append_to_note","arguments":{"relative_path":"HeadingNote.md","heading":"Overview","content":"- Added cleanly"}}}"#)
        check(appendHeadingResp?["result"]?["isError"]?.boolValue != true, "append_to_note under heading must succeed")
        let appendedHeadingRaw = (try? manager.readNote(relativePath: "HeadingNote.md").rawText) ?? ""
        check(appendedHeadingRaw.contains("- Added cleanly\n\n## Tasks"), "append_to_note under heading must preserve a blank line before the next heading")

        let missingHeadingResp = callJSON(#"{"jsonrpc":"2.0","id":92,"method":"tools/call","params":{"name":"append_to_note","arguments":{"relative_path":"HeadingNote.md","heading":"Nonexistent Section","content":"- Should fail"}}}"#)
        check(missingHeadingResp?["result"]?["isError"]?.boolValue == true, "append_to_note must fail when explicit heading is missing")
        let afterMissingHeadingRaw = (try? manager.readNote(relativePath: "HeadingNote.md").rawText) ?? ""
        check(!afterMissingHeadingRaw.contains("- Should fail"), "Failed append_to_note must not append content to the end of the note")

        let bmResp = callJSON(#"{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"set_bookmark","arguments":{"relative_path":"Welcome.md","bookmarked":true}}}"#)
        check(bmResp?["result"]?["isError"]?.boolValue != true && manager.isBookmarked(relativePath: "Welcome.md"), "set_bookmark must star Welcome.md")

        let canvasResp = callJSON(#"{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"edit_canvas","arguments":{"relative_path":"Diagrams/Flow.canvas","operation":"create","nodes":[{"temp_id":"n1","type":"text","x":0,"y":0,"width":220,"height":100,"text":"Start"},{"temp_id":"n2","type":"text","x":320,"y":0,"width":220,"height":100,"text":"End"}],"edges":[{"fromNode":"n1","toNode":"n2","label":"next"}]}}}"#)
        check(canvasResp?["result"]?["isError"]?.boolValue != true, "edit_canvas create must succeed")
        let canvasRaw = (try? manager.readNote(relativePath: "Diagrams/Flow.canvas").rawText) ?? ""
        let decodedCanvas = JSONCanvasCodec.decode(canvasRaw)
        check(decodedCanvas.nodes.count == 2 && decodedCanvas.edges.count == 1, "Canvas board must contain 2 nodes and 1 linked edge")
        check(decodedCanvas.edges.first?.fromNode == decodedCanvas.nodes.first?.id, "Canvas temp_id edge mapping must resolve to server-generated node ID")

        // Separate add_nodes -> add_edges across requests must persist temp_id resolution and reject unknown node IDs
        let addNodesResp = callJSON(#"{"jsonrpc":"2.0","id":110,"method":"tools/call","params":{"name":"edit_canvas","arguments":{"relative_path":"Diagrams/Flow.canvas","operation":"add_nodes","nodes":[{"temp_id":"hub","type":"text","x":0,"y":200,"width":220,"height":100,"text":"Hub"},{"temp_id":"spoke","type":"text","x":320,"y":200,"width":220,"height":100,"text":"Spoke"}]}}}"#)
        check(addNodesResp?["result"]?["isError"]?.boolValue != true, "edit_canvas add_nodes must succeed")
        let addNodesText = addNodesResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? "{}"
        let addNodesPayload = try? JSONDecoder().decode(MCPJSONValue.self, from: Data(addNodesText.utf8))
        let hubServerID = addNodesPayload?["temp_id_map"]?["hub"]?.stringValue
        let spokeServerID = addNodesPayload?["temp_id_map"]?["spoke"]?.stringValue
        check(hubServerID != nil && spokeServerID != nil && hubServerID != "hub" && spokeServerID != "spoke", "add_nodes must return server-generated mappings in temp_id_map")

        let addEdgesResp = callJSON(#"{"jsonrpc":"2.0","id":111,"method":"tools/call","params":{"name":"edit_canvas","arguments":{"relative_path":"Diagrams/Flow.canvas","operation":"add_edges","edges":[{"fromNode":"hub","toNode":"spoke","label":"step2"}]}}}"#)
        check(addEdgesResp?["result"]?["isError"]?.boolValue != true, "Separate add_edges using prior temp_id must succeed")
        let afterEdgeCanvas = JSONCanvasCodec.decode((try? manager.readNote(relativePath: "Diagrams/Flow.canvas").rawText) ?? "")
        let step2Edge = afterEdgeCanvas.edges.first { $0.label == "step2" }
        check(step2Edge?.fromNode == hubServerID && step2Edge?.toNode == spokeServerID, "Separate add_edges must resolve prior temp_ids to server node IDs")

        let badEdgeResp = callJSON(#"{"jsonrpc":"2.0","id":112,"method":"tools/call","params":{"name":"edit_canvas","arguments":{"relative_path":"Diagrams/Flow.canvas","operation":"add_edges","edges":[{"fromNode":"missing_node","toNode":"spoke","label":"broken"}]}}}"#)
        check(badEdgeResp?["result"]?["isError"]?.boolValue == true, "add_edges referencing unknown fromNode must return an error")
        let afterBadEdgeCanvas = JSONCanvasCodec.decode((try? manager.readNote(relativePath: "Diagrams/Flow.canvas").rawText) ?? "")
        check(!afterBadEdgeCanvas.edges.contains(where: { $0.label == "broken" }), "Failed add_edges must not write dangling edge to canvas")

        let sketchResp = callJSON(#"{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"edit_sketch","arguments":{"relative_path":"Sketches/Diagram.textrasketch","operation":"create","deck_tag":"anatomy","elements":[{"kind":"rectangle","x":10,"y":20,"width":140,"height":60,"strokeColor":"accent"},{"kind":"occlusion","x":40,"y":30,"width":80,"height":30,"occlusionIndex":1,"occlusionHint":"Cortex"}]}}}"#)
        check(sketchResp?["result"]?["isError"]?.boolValue != true, "edit_sketch create must succeed")
        let decodedSketch = SketchCodec.decode((try? manager.readNote(relativePath: "Sketches/Diagram.textrasketch").rawText) ?? "")
        check(decodedSketch.elements.count == 2 && decodedSketch.deckTag == "anatomy", "Sketch must save rectangle and occlusion mask")

        let clipResp = callJSON(#"{"jsonrpc":"2.0","id":13,"method":"tools/call","params":{"name":"clip_web_page","arguments":{"html":"<html><head><title>Swift Docs</title></head><body><main><h1>Swift Concurrency</h1><aside class=\"note\"><p class=\"label\">Note</p><p>Actors isolate state.</p></aside></main></body></html>","mode":"textraEnhanced","title":"Swift Clip"}}}"#)
        check(clipResp?["result"]?["isError"]?.boolValue != true, "clip_web_page with raw HTML must succeed")
        let clippedRaw = (try? manager.readNote(relativePath: "Clippings/Swift Clip.md").rawText) ?? ""
        check(clippedRaw.contains("Actors isolate state.") && clippedRaw.contains("[!NOTE]"), "clip_web_page must convert HTML to Textra callout Markdown")

        // Verify readAppendCreate blocks destructive update_note
        let blockedUpdate = callJSON(#"{"jsonrpc":"2.0","id":14,"method":"tools/call","params":{"name":"update_note","arguments":{"relative_path":"Welcome.md","content":"Overwrite"}}}"#)
        check(blockedUpdate?["result"]?["isError"]?.boolValue == true, "update_note must be blocked in readAppendCreate mode")

        // 7. Upgrade to Full Read / Write -> patch_block, rename_file, move_file, trash_file gate
        settings.mcpBridgeSettings.permissionMode = .fullReadWrite
        let patchResp = callJSON(#"{"jsonrpc":"2.0","id":15,"method":"tools/call","params":{"name":"patch_block","arguments":{"relative_path":"Welcome.md","block_id":"intro-block","new_content":"Updated Swift concurrency overview."}}}"#)
        check(patchResp?["result"]?["isError"]?.boolValue != true, "patch_block must succeed in Full Read / Write")
        check(flushedPaths.contains("Welcome.md"), "Mutating MCP tools must flush unsaved editor buffers first")
        let updatedWelcome = (try? manager.readNote(relativePath: "Welcome.md").rawText) ?? ""
        check(updatedWelcome.contains("Updated Swift concurrency overview. ^intro-block"), "patch_block must preserve ^block-id")

        let badRenameResp = callJSON(#"{"jsonrpc":"2.0","id":160,"method":"tools/call","params":{"name":"rename_file","arguments":{"relative_path":"Sync Review.md","new_name":"Archive/Architecture Sync.md"}}}"#)
        check(badRenameResp?["result"]?["isError"]?.boolValue == true, "rename_file must reject '/' path separators")

        let renameResp = callJSON(#"{"jsonrpc":"2.0","id":16,"method":"tools/call","params":{"name":"rename_file","arguments":{"relative_path":"Sync Review.md","new_name":"Architecture Sync.md"}}}"#)
        check(renameResp?["result"]?["isError"]?.boolValue != true, "rename_file must succeed")

        let moveResp = callJSON(#"{"jsonrpc":"2.0","id":161,"method":"tools/call","params":{"name":"move_file","arguments":{"relative_path":"Architecture Sync.md","destination_folder":"Archive"}}}"#)
        check(moveResp?["result"]?["isError"]?.boolValue != true, "move_file must succeed")
        check((try? manager.readNote(relativePath: "Archive/Architecture Sync.md").rawText.contains("MCP Bridge")) == true, "Renamed and moved note must exist at destination")

        // trash_file stays denied until allowTrashDeletion == true
        let trashDenied = callJSON(#"{"jsonrpc":"2.0","id":17,"method":"tools/call","params":{"name":"trash_file","arguments":{"relative_path":"Archive/Architecture Sync.md"}}}"#)
        check(trashDenied?["result"]?["isError"]?.boolValue == true, "trash_file must remain denied while allowTrashDeletion is false")

        let updateByTempResp = callJSON(#"{"jsonrpc":"2.0","id":18,"method":"tools/call","params":{"name":"edit_canvas","arguments":{"relative_path":"Diagrams/Flow.canvas","operation":"update_nodes","nodes":[{"id":"hub","text":"Updated Hub"}]}}}"#)
        check(updateByTempResp?["result"]?["isError"]?.boolValue != true, "update_nodes referencing session temp_id must succeed")
        let updatedFlowCanvas = JSONCanvasCodec.decode((try? manager.readNote(relativePath: "Diagrams/Flow.canvas").rawText) ?? "")
        check(updatedFlowCanvas.nodes.first(where: { $0.id == hubServerID })?.text == "Updated Hub", "update_nodes using temp_id must update the target node")

        let missingCanvasNodeResp = callJSON(#"{"jsonrpc":"2.0","id":181,"method":"tools/call","params":{"name":"edit_canvas","arguments":{"relative_path":"Diagrams/Flow.canvas","operation":"update_nodes","nodes":[{"id":"nonexistent_node_id","text":"Should Fail"}]}}}"#)
        check(missingCanvasNodeResp?["result"]?["isError"]?.boolValue == true, "edit_canvas update_nodes must reject nonexistent node ID")

        let badSketchUUIDResp = callJSON(#"{"jsonrpc":"2.0","id":182,"method":"tools/call","params":{"name":"edit_sketch","arguments":{"relative_path":"Sketches/Diagram.textrasketch","operation":"update_elements","elements":[{"id":"not-a-uuid","text":"Bad"}]}}}"#)
        check(badSketchUUIDResp?["result"]?["isError"]?.boolValue == true, "edit_sketch update_elements must reject invalid UUID strings")

        let missingSketchUUIDResp = callJSON("{\"jsonrpc\":\"2.0\",\"id\":183,\"method\":\"tools/call\",\"params\":{\"name\":\"edit_sketch\",\"arguments\":{\"relative_path\":\"Sketches/Diagram.textrasketch\",\"operation\":\"update_elements\",\"elements\":[{\"id\":\"\(UUID().uuidString)\",\"text\":\"Missing\"}]}}}")
        check(missingSketchUUIDResp?["result"]?["isError"]?.boolValue == true, "edit_sketch update_elements must reject nonexistent element UUIDs")

        if let existingElID = decodedSketch.elements.first?.id.uuidString {
            let okSketchUpdate = callJSON("{\"jsonrpc\":\"2.0\",\"id\":184,\"method\":\"tools/call\",\"params\":{\"name\":\"edit_sketch\",\"arguments\":{\"relative_path\":\"Sketches/Diagram.textrasketch\",\"operation\":\"update_elements\",\"elements\":[{\"id\":\"\(existingElID)\",\"text\":\"Updated Rect\"}]}}}")
            check(okSketchUpdate?["result"]?["isError"]?.boolValue != true, "edit_sketch update_elements with existing UUID must succeed")
        }

        let replaceCanvasResp = callJSON(#"{"jsonrpc":"2.0","id":19,"method":"tools/call","params":{"name":"edit_canvas","arguments":{"relative_path":"Diagrams/Flow.canvas","operation":"replace","nodes":[{"temp_id":"fresh","type":"text","x":0,"y":0,"width":220,"height":100,"text":"Fresh"}]}}}"#)
        check(replaceCanvasResp?["result"]?["isError"]?.boolValue != true, "edit_canvas replace must succeed")
        let staleEdgeResp = callJSON(#"{"jsonrpc":"2.0","id":20,"method":"tools/call","params":{"name":"edit_canvas","arguments":{"relative_path":"Diagrams/Flow.canvas","operation":"add_edges","edges":[{"fromNode":"hub","toNode":"fresh","label":"stale"}]}}}"#)
        check(staleEdgeResp?["result"]?["isError"]?.boolValue == true, "replace must clear prior temp_id mappings so stale temp_id fails")

        // Verify AI Recovery collected AI-tagged snapshots across mutations
        if let vID = manager.activeVault?.id {
            let aiSnaps = manager.recoveryStore.listAISnapshots(vaultID: vID)
            check(aiSnaps.count >= 5, "AI Recovery must record AI-tagged snapshots for creates, updates, clips, canvas, and sketches")
            check(aiSnaps.allSatisfy { $0.origin == .ai && ($0.label?.hasPrefix("MCP · ") == true) }, "All AI snapshots must carry MCP tool labels")
        }
    }

    static func testMCPExtendedToolsKanbanPropertiesRecoveryAndPrompts() {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("textra-mcp-ext-\(UUID().uuidString)", isDirectory: true)
        let vaultDir = tempRoot.appendingPathComponent("Vault", isDirectory: true)
        let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("Storage", isDirectory: true)
        try? fm.createDirectory(at: vaultDir.appendingPathComponent("Templates", isDirectory: true), withIntermediateDirectories: true)

        try? "---\nstatus: draft\ntags: [swift, mcp]\n---\n# Alpha\n\nLinks to [[Beta]] and [[MissingTarget]].\n\n#cards\nWhat is Actor isolation? :: Compile-time data-race safety.\n".write(
            to: vaultDir.appendingPathComponent("Alpha.md"),
            atomically: true,
            encoding: .utf8
        )
        try? "# Beta\n\nReferenced by Alpha.\n".write(
            to: vaultDir.appendingPathComponent("Beta.md"),
            atomically: true,
            encoding: .utf8
        )
        try? "# Orphan\n\nStandalone note.\n".write(
            to: vaultDir.appendingPathComponent("Orphan.md"),
            atomically: true,
            encoding: .utf8
        )
        try? "# <% tp.file.title %>\nPrompt: <% tp.system.prompt(\"Agenda Topic\", \"Sync\") %>\n".write(
            to: vaultDir.appendingPathComponent("Templates/Daily Standup.md"),
            atomically: true,
            encoding: .utf8
        )

        let suiteName = "textra.mcpext.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let settings = AppSettings(defaults: defaults, storageDirectoryOverride: storageDir)
        settings.setPlugin(.mcpBridge, enabled: true)
        settings.mcpBridgeSettings.permissionMode = .fullReadWrite
        settings.mcpBridgeSettings.allowTrashDeletion = true

        let manager = VaultManager(defaults: defaults, fileManager: fm, cacheDirectoryOverride: cacheDir)
        do {
            try manager.openVault(at: vaultDir, syntax: settings.syntaxExtensions)
        } catch {
            check(false, "Failed to open ext vault: \(error)")
            return
        }

        let ocr = VaultOCRIndex(databaseURL: nil)
        ocr.upsertPreextractedText(
            relativePath: "Assets/Architecture.pdf",
            fullText: "Swift 6 Concurrency and Actor Isolation Blueprint",
            pages: [OCRPageText(page: 2, text: "Actor Isolation Blueprint")]
        )

        let adapter = CoreMCPVaultAdapter(appSettings: settings, vaultManager: manager, ocrIndex: ocr)
        adapter.removeDirectlyInTests = true
        let handler = MCPProtocolHandler(adapter: adapter)

        func callJSON(_ json: String) -> MCPJSONValue? {
            let outcome = runAsyncSync {
                await handler.handleHTTPBody(Data(json.utf8))
            }
            guard case .jsonResponse(_, let data) = outcome else { return nil }
            return try? JSONDecoder().decode(MCPJSONValue.self, from: data)
        }

        // 1. Initialize advertises prompts capability & prompts/list + prompts/get work
        let initResp = callJSON(#"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2025-03-26","capabilities":{}}}"#)
        check(initResp?["result"]?["capabilities"]?["prompts"] != nil, "initialize must advertise prompts capability")

        let promptsList = callJSON(#"{"jsonrpc":"2.0","id":2,"method":"prompts/list"}"#)
        let promptNames = Set((promptsList?["result"]?["prompts"]?.arrayValue ?? []).compactMap { $0["name"]?.stringValue })
        check(promptNames.contains("daily_review") && promptNames.contains("template:Daily Standup"), "prompts/list must include built-in and template prompts")

        let promptGet = callJSON(#"{"jsonrpc":"2.0","id":3,"method":"prompts/get","params":{"name":"template:Daily Standup","arguments":{"Agenda Topic":"Roadmap Q1"}}}"#)
        let promptMsg = promptGet?["result"]?["messages"]?.arrayValue?.first?["content"]?["text"]?.stringValue ?? ""
        check(promptMsg.contains("Roadmap Q1"), "prompts/get must render template prompt arguments")

        // 2. Folder management (create_folder, list_folders, delete_empty_folder)
        let mkResp = callJSON(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"create_folder","arguments":{"folder_path":"Workspace/Scratch"}}}"#)
        check(mkResp?["result"]?["isError"]?.boolValue != true, "create_folder must succeed")

        let listFoldersResp = callJSON(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"list_folders","arguments":{}}}"#)
        let listFoldersText = listFoldersResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(listFoldersText.contains("Workspace/Scratch"), "list_folders must list nested empty folders")

        // Non-empty folder deletion must fail safely
        let nonEmptyDel = callJSON(#"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"delete_empty_folder","arguments":{"folder_path":"Templates"}}}"#)
        check(nonEmptyDel?["result"]?["isError"]?.boolValue == true, "delete_empty_folder must refuse non-empty folder")

        let emptyDel = callJSON(#"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"delete_empty_folder","arguments":{"folder_path":"Workspace/Scratch"}}}"#)
        check(emptyDel?["result"]?["isError"]?.boolValue != true, "delete_empty_folder must trash empty folder when allowed")

        // 3. YAML property updates preserving Markdown body verbatim
        let propResp = callJSON(#"{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"update_properties","arguments":{"relative_path":"Alpha.md","set":{"status":"published","priority":1,"reviewers":["Alice","Bob"]},"remove":["tags"]}}}"#)
        check(propResp?["result"]?["isError"]?.boolValue != true, "update_properties must succeed")
        let alphaAfterProp = (try? manager.readNote(relativePath: "Alpha.md").rawText) ?? ""
        check(alphaAfterProp.contains("status: published") && alphaAfterProp.contains("reviewers: [Alice, Bob]") && !alphaAfterProp.contains("tags:") && alphaAfterProp.contains("Links to [[Beta]]"), "update_properties must update YAML cleanly while preserving body verbatim")

        let nestedPropResp = callJSON(#"{"jsonrpc":"2.0","id":81,"method":"tools/call","params":{"name":"update_properties","arguments":{"relative_path":"Alpha.md","set":{"meta":{"nested":1}}}}}"#)
        check(nestedPropResp?["result"]?["isError"]?.boolValue == true, "update_properties must reject nested object values instead of dropping them")

        // 4. Kanban create, add_card, read_kanban, move_card
        let kCreate = callJSON(#"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"edit_kanban","arguments":{"relative_path":"Boards/Sprint.md","operation":"create","columns":["Backlog","Done"]}}}"#)
        check(kCreate?["result"]?["isError"]?.boolValue != true, "edit_kanban create must succeed")
        let kAdd = callJSON(#"{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"edit_kanban","arguments":{"relative_path":"Boards/Sprint.md","operation":"add_card","column_title":"Backlog","card_title":"Implement Graph Tool"}}}"#)
        check(kAdd?["result"]?["isError"]?.boolValue != true, "edit_kanban add_card must succeed")
        let kRead = callJSON(#"{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"read_kanban","arguments":{"relative_path":"Boards/Sprint.md"}}}"#)
        let kReadText = kRead?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(kReadText.contains("Implement Graph Tool"), "read_kanban must return parsed Kanban card")

        // Extract card ID, move it to Done, then IMMEDIATELY update using the new card_id returned by move_card
        if let innerData = kReadText.data(using: .utf8),
           let innerObj = try? JSONDecoder().decode(MCPJSONValue.self, from: innerData),
           let cardID = innerObj["columns"]?.arrayValue?.first?["cards"]?.arrayValue?.first?["id"]?.stringValue {
            let kMove = callJSON(#"{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"edit_kanban","arguments":{"relative_path":"Boards/Sprint.md","operation":"move_card","card_id":"\#(cardID)","target_column_title":"Done"}}}"#)
            check(kMove?["result"]?["isError"]?.boolValue != true, "edit_kanban move_card must succeed")
            let sprintRaw = (try? manager.readNote(relativePath: "Boards/Sprint.md").rawText) ?? ""
            check(sprintRaw.contains("## Done\n- [ ] Implement Graph Tool"), "Moved card must appear under ## Done")

            let kMoveText = kMove?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
            if let moveData = kMoveText.data(using: .utf8),
               let moveObj = try? JSONDecoder().decode(MCPJSONValue.self, from: moveData),
               let movedID = moveObj["columns"]?.arrayValue?.last?["cards"]?.arrayValue?.first?["id"]?.stringValue {
                let kUpdate = callJSON(#"{"jsonrpc":"2.0","id":121,"method":"tools/call","params":{"name":"edit_kanban","arguments":{"relative_path":"Boards/Sprint.md","operation":"update_card","card_id":"\#(movedID)","card_title":"Implement Graph Tool v2"}}}"#)
                check(kUpdate?["result"]?["isError"]?.boolValue != true, "Chained edit_kanban update_card using returned card_id must succeed without re-reading")
                let updatedSprintRaw = (try? manager.readNote(relativePath: "Boards/Sprint.md").rawText) ?? ""
                check(updatedSprintRaw.contains("## Done\n- [ ] Implement Graph Tool v2"), "Updated card title must persist")
            } else {
                check(false, "Expected reparsed card UUID in move_card response")
            }

            let badCardResp = callJSON(#"{"jsonrpc":"2.0","id":122,"method":"tools/call","params":{"name":"edit_kanban","arguments":{"relative_path":"Boards/Sprint.md","operation":"toggle_card","card_id":"\#(UUID().uuidString)"}}}"#)
            check(badCardResp?["result"]?["isError"]?.boolValue == true, "edit_kanban with nonexistent card_id must return an error")
        } else {
            check(false, "Expected card UUID from read_kanban")
        }

        // 5. Flashcards create with custom deck_tag, list_flashcards (suffix & full deck match), and review_flashcard
        let fcCreateCustom = callJSON(#"{"jsonrpc":"2.0","id":130,"method":"tools/call","params":{"name":"create_flashcard","arguments":{"relative_path":"Beta.md","kind":"singleLine","front":"What is MCP?","back":"Model Context Protocol","deck_tag":"mcp-test-deck"}}}"#)
        let fcCreateCustomText = fcCreateCustom?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(fcCreateCustom?["result"]?["isError"]?.boolValue != true && fcCreateCustomText.contains("flashcards/mcp-test-deck"), "create_flashcard must return normalized deck_tag")
        let tomlSnippet = settings.mcpBridgeSettings.clientConfigTOMLSnippet()
        check(tomlSnippet.contains("[mcp_servers.textra]") && tomlSnippet.contains("http://127.0.0.1:\(settings.mcpBridgeSettings.port)/mcp") && tomlSnippet.contains("[mcp_servers.textra.http_headers]"), "clientConfigTOMLSnippet must generate valid TOML MCP client config")
        let yamlSnippet = settings.mcpBridgeSettings.clientConfigYAMLSnippet()
        check(yamlSnippet.contains("mcpServers:") && yamlSnippet.contains("  textra:") && yamlSnippet.contains("    url: \"http://127.0.0.1:\(settings.mcpBridgeSettings.port)/mcp\"") && yamlSnippet.contains("      Authorization: \"Bearer "), "clientConfigYAMLSnippet must generate valid YAML MCP client config")
        let customDeckList = callJSON(#"{"jsonrpc":"2.0","id":131,"method":"tools/call","params":{"name":"list_flashcards","arguments":{"deck_tag":"mcp-test-deck"}}}"#)
        let customDeckText = customDeckList?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(customDeckText.contains("What is MCP?") && customDeckText.contains("flashcards/mcp-test-deck"), "list_flashcards must index and match custom sub-deck tags")

        // 5. Flashcards list & review
        let fcList = callJSON(#"{"jsonrpc":"2.0","id":13,"method":"tools/call","params":{"name":"list_flashcards","arguments":{"due_only":true}}}"#)
        let fcText = fcList?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(fcText.contains("What is Actor isolation?"), "list_flashcards must return due Markdown flashcard")
        if let innerData = fcText.data(using: .utf8),
           let innerObj = try? JSONDecoder().decode(MCPJSONValue.self, from: innerData),
           let cardID = innerObj["cards"]?.arrayValue?.first?["card_id"]?.stringValue {
            let fcRev = callJSON(#"{"jsonrpc":"2.0","id":14,"method":"tools/call","params":{"name":"review_flashcard","arguments":{"card_id":"\#(cardID)","rating":"good"}}}"#)
            let revText = fcRev?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
            check(fcRev?["result"]?["isError"]?.boolValue != true && revText.contains("\"interval_days\" : 1"), "review_flashcard must schedule next SM-2 interval")
        } else {
            check(false, "Expected card_id from list_flashcards")
        }

        // 6. Safe Recovery: list_recovery_snapshots + restore_snapshot captures pre-restore state & preserves prior snapshots
        let snapsBefore = callJSON(#"{"jsonrpc":"2.0","id":15,"method":"tools/call","params":{"name":"list_recovery_snapshots","arguments":{"relative_path":"Alpha.md","ai_only":true}}}"#)
        let snapsBeforeText = snapsBefore?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        if let innerData = snapsBeforeText.data(using: .utf8),
           let innerObj = try? JSONDecoder().decode(MCPJSONValue.self, from: innerData),
           let snapList = innerObj["snapshots"]?.arrayValue,
           let targetSnapID = snapList.first?["snapshot_id"]?.stringValue {
            let initialCount = snapList.count
            let restoreResp = callJSON(#"{"jsonrpc":"2.0","id":16,"method":"tools/call","params":{"name":"restore_snapshot","arguments":{"relative_path":"Alpha.md","snapshot_id":"\#(targetSnapID)"}}}"#)
            check(restoreResp?["result"]?["isError"]?.boolValue != true, "restore_snapshot must succeed")

            let alphaRestored = (try? manager.readNote(relativePath: "Alpha.md").rawText) ?? ""
            check(alphaRestored.contains("status: draft") && alphaRestored.contains("tags: [swift, mcp]"), "restore_snapshot must revert Alpha.md to pre-edit state")

            let snapsAfter = callJSON(#"{"jsonrpc":"2.0","id":17,"method":"tools/call","params":{"name":"list_recovery_snapshots","arguments":{"relative_path":"Alpha.md","ai_only":true}}}"#)
            let snapsAfterText = snapsAfter?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
            if let afterData = snapsAfterText.data(using: .utf8),
               let afterObj = try? JSONDecoder().decode(MCPJSONValue.self, from: afterData),
               let afterList = afterObj["snapshots"]?.arrayValue {
                check(afterList.count == initialCount + 1, "restore_snapshot must add a pre-restore backup snapshot and never delete existing snapshots")
                check(afterList.first?["label"]?.stringValue?.contains("before restore_snapshot") == true, "Newest snapshot must record pre-restore state")
            } else {
                check(false, "Expected JSON response from list_recovery_snapshots")
            }
        } else {
            check(false, "Expected snapshot_id for Alpha.md before restore test")
        }

        // 7. Graph stats, OCR search, and open_note
        let graphResp = callJSON(#"{"jsonrpc":"2.0","id":18,"method":"tools/call","params":{"name":"get_graph_stats","arguments":{}}}"#)
        let graphText = graphResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(graphText.contains("Orphan.md") && graphText.contains("MissingTarget"), "get_graph_stats must identify orphans and unresolved wikilinks")

        let ocrResp = callJSON(#"{"jsonrpc":"2.0","id":19,"method":"tools/call","params":{"name":"search_ocr","arguments":{"query":"Blueprint"}}}"#)
        let ocrText = ocrResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(ocrText.contains("Assets/Architecture.pdf") && ocrText.contains("\"page_number\" : 2"), "search_ocr must match OCR-indexed PDF page")

        let openResp = callJSON(#"{"jsonrpc":"2.0","id":20,"method":"tools/call","params":{"name":"open_note","arguments":{"relative_path":"Alpha.md","line_number":5}}}"#)
        check(openResp?["result"]?["isError"]?.boolValue != true && adapter.openedPaths.last?.relativePath == "Alpha.md" && adapter.openedPaths.last?.lineNumber == 5, "open_note must delegate file and line number to workspace adapter")
    }

    static func testMCPBridgeV2Tools() {
        check(MCPToolCatalog.allTools.count == 52, "MCPToolCatalog must define all 52 tools")
        check(MCPToolCatalog.tool(named: "move_or_rename_file") == nil, "Legacy move_or_rename_file must be removed")

        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("textra-mcp-v2-\(UUID().uuidString)", isDirectory: true)
        let vaultOneDir = tempRoot.appendingPathComponent("SourceOne", isDirectory: true)
        let vaultTwoDir = tempRoot.appendingPathComponent("SourceTwo", isDirectory: true)
        let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("Storage", isDirectory: true)
        try? fm.createDirectory(at: vaultOneDir.appendingPathComponent("Private", isDirectory: true), withIntermediateDirectories: true)
        try? fm.createDirectory(at: vaultTwoDir, withIntermediateDirectories: true)

        let hugeNote = """
        ---
        title: Huge Architecture Note
        ---
        # Architecture

        High-level architecture summary.

        ```python
        # NOT A HEADING COMMENT
        def hello():
            return "MCP_GREP_TARGET_42"
        ```

        ## Storage Layer

        Details about SQLite FTS5.

        ### Indexing Pipeline

        Incremental index updates.

        #### FTS Tokenizer

        Porter stemmer configuration line.

        ## Sync Layer

        ### Notes

        Sync layer notes body.

        ## Archive

        ### Notes

        Archive repeated heading body. ^key-anchor

        ## Task Checklist

        - [ ] Ship v2 bridge tools
        - [x] Verify sandbox entitlements
        """
        try? hugeNote.write(to: vaultOneDir.appendingPathComponent("Architecture.md"), atomically: true, encoding: .utf8)
        try? "# Hidden\nSecret phrase MCP_GREP_TARGET_42.\n".write(
            to: vaultOneDir.appendingPathComponent("Private/Secret.md"),
            atomically: true,
            encoding: .utf8
        )
        try? "# Second Vault Note\nWelcome to Source Two.\n".write(
            to: vaultTwoDir.appendingPathComponent("Overview.md"),
            atomically: true,
            encoding: .utf8
        )

        let suiteName = "textra.mcpv2.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)

        let settings = AppSettings(defaults: defaults, storageDirectoryOverride: storageDir)
        settings.setPlugin(.mcpBridge, enabled: true)
        settings.mcpBridgeSettings.permissionMode = .fullReadWrite
        settings.mcpBridgeSettings.blockedFolderPrefixes = ["Private"]

        let manager = VaultManager(defaults: defaults, fileManager: fm, cacheDirectoryOverride: cacheDir)
        do {
            try manager.openVault(at: vaultTwoDir, syntax: settings.syntaxExtensions)
            try manager.openVault(at: vaultOneDir, syntax: settings.syntaxExtensions)
        } catch {
            check(false, "Failed to open v2 vaults: \(error)")
            return
        }

        let adapter = CoreMCPVaultAdapter(appSettings: settings, vaultManager: manager)
        let handler = MCPProtocolHandler(adapter: adapter)

        func callJSON(_ json: String) -> MCPJSONValue? {
            let outcome = runAsyncSync {
                await handler.handleHTTPBody(Data(json.utf8))
            }
            guard case .jsonResponse(_, let data) = outcome else { return nil }
            return try? JSONDecoder().decode(MCPJSONValue.self, from: data)
        }

        // 1. grep_vault: literal, context_lines, regex, and blocked folder isolation
        let grepResp = callJSON(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"grep_vault","arguments":{"pattern":"MCP_GREP_TARGET_\\d+","is_regex":true,"context_lines":1}}}"#)
        let grepText = grepResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(grepResp?["result"]?["isError"]?.boolValue != true, "grep_vault regex must succeed")
        check(grepText.contains("Architecture.md") && grepText.contains("def hello():") && !grepText.contains("Private/Secret.md"), "grep_vault must include context lines and respect blocked folders")

        // 2. read_note_outline ignores code-fence `#` comments & reports line counts
        let outlineResp = callJSON(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"read_note_outline","arguments":{"relative_path":"Architecture.md"}}}"#)
        let outlineText = outlineResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(outlineText.contains("\"title\" : \"Storage Layer\"") && !outlineText.contains("NOT A HEADING COMMENT"), "read_note_outline must skip fenced code-block comments")

        // 3. read_note_section: subheading_depth = 0, 1, Path disambiguation, lines, block_id, read_note max_lines
        let depth0Resp = callJSON(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"read_note_section","arguments":{"relative_path":"Architecture.md","heading":"Storage Layer","subheading_depth":0}}}"#)
        let depth0Text = depth0Resp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(depth0Text.contains("Details about SQLite FTS5.") && !depth0Text.contains("Porter stemmer configuration line.") && depth0Text.contains("Indexing Pipeline"), "read_note_section depth 0 must return intro and list omitted child sections")

        let depth1Resp = callJSON(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"read_note_section","arguments":{"relative_path":"Architecture.md","heading":"Storage Layer","subheading_depth":1}}}"#)
        let depth1Text = depth1Resp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(depth1Text.contains("Incremental index updates.") && !depth1Text.contains("Porter stemmer configuration line.") && depth1Text.contains("FTS Tokenizer"), "read_note_section depth 1 must include ### but omit ####")

        let pathHeadingResp = callJSON(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"read_note_section","arguments":{"relative_path":"Architecture.md","heading":"Archive > Notes"}}}"#)
        let pathHeadingText = pathHeadingResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(pathHeadingText.contains("Archive repeated heading body."), "read_note_section must disambiguate duplicate headings via 'Parent > Child'")

        let lineSliceResp = callJSON(#"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"read_note_section","arguments":{"relative_path":"Architecture.md","start_line":4,"end_line":6}}}"#)
        let lineSliceText = lineSliceResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(lineSliceText.contains("# Architecture"), "read_note_section start_line/end_line slice must work")

        let blockSliceResp = callJSON(#"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"read_note_section","arguments":{"relative_path":"Architecture.md","block_id":"key-anchor"}}}"#)
        let blockSliceText = blockSliceResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(blockSliceText.contains("Archive repeated heading body."), "read_note_section block_id mode must extract anchored block")

        let cappedReadResp = callJSON(#"{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"read_note","arguments":{"relative_path":"Architecture.md","max_lines":5}}}"#)
        let cappedReadText = cappedReadResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        if let readData = cappedReadText.data(using: .utf8),
           let readObj = try? JSONDecoder().decode(MCPJSONValue.self, from: readData) {
            let rawTextSlice = readObj["raw_text"]?.stringValue ?? ""
            check(readObj["truncated"]?.boolValue == true && !rawTextSlice.contains("Details about SQLite FTS5."), "read_note max_lines must truncate raw_text cleanly")
        } else {
            check(false, "Expected valid JSON from capped read_note")
        }

        // 4. toggle_task idempotent completed parameter
        let archText = (try? manager.readNote(relativePath: "Architecture.md").rawText) ?? ""
        let tasks = TasksEngine.extractTasks(fromRawText: archText, relativePath: "Architecture.md", noteTitle: "Architecture")
        if let firstOpenTask = tasks.first(where: { !$0.isCompleted }) {
            let noopFalse = callJSON(#"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"toggle_task","arguments":{"relative_path":"Architecture.md","line_number":\#(firstOpenTask.lineNumber),"completed":false}}}"#)
            let noopText = noopFalse?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
            check(noopText.contains("\"changed\" : false") && noopText.contains("\"now_completed\" : false"), "toggle_task with matching completed state must be idempotent no-op")

            let markDone = callJSON(#"{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"toggle_task","arguments":{"relative_path":"Architecture.md","line_number":\#(firstOpenTask.lineNumber),"completed":true}}}"#)
            let doneText = markDone?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
            check(doneText.contains("\"changed\" : true") && doneText.contains("\"now_completed\" : true"), "toggle_task completed:true must mark task done")
        } else {
            check(false, "Expected open task in Architecture.md")
        }

        // 5. list_sources & switch_source permission gate
        let sourcesResp = callJSON(#"{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"list_sources","arguments":{}}}"#)
        let sourcesText = sourcesResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(sourcesText.contains("SourceOne") && sourcesText.contains("SourceTwo"), "list_sources must list connected sources")

        let switchDenied = callJSON(#"{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"switch_source","arguments":{"name":"SourceTwo"}}}"#)
        check(switchDenied?["result"]?["isError"]?.boolValue == true && manager.activeVault?.name == "SourceOne", "switch_source must be denied when allowSourceSwitching is false")

        settings.mcpBridgeSettings.allowSourceSwitching = true
        let switchOK = callJSON(#"{"jsonrpc":"2.0","id":13,"method":"tools/call","params":{"name":"switch_source","arguments":{"name":"SourceTwo"}}}"#)
        check(switchOK?["result"]?["isError"]?.boolValue != true && manager.activeVault?.name == "SourceTwo", "switch_source must switch to authorized SourceTwo when permitted")

        // 6. get_app_ui_state, control_app_ui, update_app_settings & hard MCP block
        let uiStateResp = callJSON(#"{"jsonrpc":"2.0","id":14,"method":"tools/call","params":{"name":"get_app_ui_state","arguments":{}}}"#)
        let uiStateText = uiStateResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(uiStateText.contains("SourceTwo") && !uiStateText.contains(settings.mcpBridgeSettings.bearerToken), "get_app_ui_state must return state without leaking MCP token")

        let uiDenied = callJSON(#"{"jsonrpc":"2.0","id":15,"method":"tools/call","params":{"name":"control_app_ui","arguments":{"standard_sub_mode":"reading"}}}"#)
        let settingsDenied = callJSON(#"{"jsonrpc":"2.0","id":16,"method":"tools/call","params":{"name":"update_app_settings","arguments":{"theme_preset":"midnightInk"}}}"#)
        check(uiDenied?["result"]?["isError"]?.boolValue == true && settingsDenied?["result"]?["isError"]?.boolValue == true, "control_app_ui and update_app_settings must be denied when allowAppUIAndSettingsControl is false")

        settings.mcpBridgeSettings.allowAppUIAndSettingsControl = true
        let uiOK = callJSON(#"{"jsonrpc":"2.0","id":17,"method":"tools/call","params":{"name":"control_app_ui","arguments":{"open_note_path":"Overview.md","standard_sub_mode":"reading","left_sidebar_visible":false,"center_mode":"editor","split_mode":"linkedPreview"}}}"#)
        check(uiOK?["result"]?["isError"]?.boolValue != true && adapter.mockUIState.activeNotePath == "Overview.md" && adapter.mockUIState.standardSubMode == "reading" && !adapter.mockUIState.isLeftSidebarVisible, "control_app_ui must update UI state when permitted")

        let settingsOK = callJSON(#"{"jsonrpc":"2.0","id":18,"method":"tools/call","params":{"name":"update_app_settings","arguments":{"theme_preset":"midnightInk","editor_font_size":18,"plugins":{"tasks":false}}}}"#)
        check(settingsOK?["result"]?["isError"]?.boolValue != true && settings.themePreset == .midnightInk && settings.editorFontSize == 18 && !settings.isPluginEnabled(.tasks), "update_app_settings must update allowed settings and non-MCP plugins")

        // Hard block on MCP Bridge & privacy settings even when allowAppUIAndSettingsControl == true
        let mcpToggleBlocked = callJSON(#"{"jsonrpc":"2.0","id":19,"method":"tools/call","params":{"name":"update_app_settings","arguments":{"plugins":{"mcpBridge":false}}}}"#)
        let mcpKeyBlocked = callJSON(#"{"jsonrpc":"2.0","id":20,"method":"tools/call","params":{"name":"update_app_settings","arguments":{"mcp_bridge_port":12345}}}"#)
        check(mcpToggleBlocked?["result"]?["isError"]?.boolValue == true && settings.isPluginEnabled(.mcpBridge), "update_app_settings must hard-block disabling mcpBridge plugin")
        check(mcpKeyBlocked?["result"]?["isError"]?.boolValue == true, "update_app_settings must hard-block MCP configuration keys")

        // 7. Hidden vaults (hidden sources) privacy boundary & Codable round-trip
        guard let sourceTwoID = manager.activeVault?.id else {
            check(false, "Expected SourceTwo to be active")
            return
        }
        settings.mcpBridgeSettings.hiddenVaultIDs = [sourceTwoID.uuidString]
        let encodedSettings = try! JSONEncoder().encode(settings.mcpBridgeSettings)
        let decodedSettings = try! JSONDecoder().decode(MCPBridgeSettings.self, from: encodedSettings)
        check(
            decodedSettings.isVaultHidden(id: sourceTwoID) && decodedSettings.isVaultHidden(idString: sourceTwoID.uuidString.lowercased()),
            "hiddenVaultIDs must round-trip via Codable and match case-insensitively"
        )

        let hiddenSourcesResp = callJSON(#"{"jsonrpc":"2.0","id":21,"method":"tools/call","params":{"name":"list_sources","arguments":{}}}"#)
        let hiddenSourcesText = hiddenSourcesResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(
            hiddenSourcesText.contains("SourceOne")
                && !hiddenSourcesText.contains("SourceTwo")
                && !hiddenSourcesText.contains(sourceTwoID.uuidString)
                && hiddenSourcesText.contains("\"active_source_id\" : null")
                && hiddenSourcesText.contains("\"active_source_name\" : null")
                && hiddenSourcesText.contains("\"count\" : 1"),
            "list_sources must omit hidden SourceTwo and null out active_source fields when active vault is hidden (got: \(hiddenSourcesText))"
        )

        for (reqID, toolName) in [(22, "get_vault_info"), (23, "get_active_note"), (24, "list_files")] {
            let resp = callJSON(#"{"jsonrpc":"2.0","id":\#(reqID),"method":"tools/call","params":{"name":"\#(toolName)","arguments":{}}}"#)
            let errText = resp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
            check(
                resp?["result"]?["isError"]?.boolValue == true
                    && errText.localizedCaseInsensitiveContains("hidden")
                    && !errText.contains("SourceTwo")
                    && !errText.contains(sourceTwoID.uuidString)
                    && !errText.contains("Overview.md"),
                "\(toolName) must return hidden error with zero vault/note data (got: \(errText))"
            )
        }

        let hiddenResources = callJSON(#"{"jsonrpc":"2.0","id":25,"method":"resources/list","params":{}}"#)
        check(hiddenResources?["result"]?["resources"]?.arrayValue?.isEmpty == true, "resources/list must return empty array when active vault is hidden")

        let hiddenUIResp = callJSON(#"{"jsonrpc":"2.0","id":26,"method":"tools/call","params":{"name":"get_app_ui_state","arguments":{}}}"#)
        let hiddenUIText = hiddenUIResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(
            hiddenUIText.contains("\"active_source_name\" : null")
                && hiddenUIText.contains("\"active_source_id\" : null")
                && hiddenUIText.contains("\"active_note_path\" : null")
                && hiddenUIText.contains("\"open_tabs\" : [")
                && !hiddenUIText.contains("SourceTwo")
                && !hiddenUIText.contains(sourceTwoID.uuidString)
                && !hiddenUIText.contains("Overview.md"),
            "get_app_ui_state must redact active source and tabs when active vault is hidden (got: \(hiddenUIText))"
        )

        let switchMissing = callJSON(#"{"jsonrpc":"2.0","id":27,"method":"tools/call","params":{"name":"switch_source","arguments":{"name":"DoesNotExist"}}}"#)
        let switchHiddenName = callJSON(#"{"jsonrpc":"2.0","id":28,"method":"tools/call","params":{"name":"switch_source","arguments":{"name":"SourceTwo"}}}"#)
        let switchHiddenID = callJSON(#"{"jsonrpc":"2.0","id":29,"method":"tools/call","params":{"name":"switch_source","arguments":{"source_id":"\#(sourceTwoID.uuidString)"}}}"#)
        let missingErr = switchMissing?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        let hiddenNameErr = switchHiddenName?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        let hiddenIDErr = switchHiddenID?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(
            switchMissing?["result"]?["isError"]?.boolValue == true
                && switchHiddenName?["result"]?["isError"]?.boolValue == true
                && switchHiddenID?["result"]?["isError"]?.boolValue == true
                && missingErr == "Connected Source 'DoesNotExist' was not found."
                && hiddenNameErr == "Connected Source 'SourceTwo' was not found."
                && hiddenIDErr == "Connected Source '\(sourceTwoID.uuidString)' was not found.",
            "switch_source to hidden vault must return the exact same error format as a nonexistent vault"
        )

        let switchToVisible = callJSON(#"{"jsonrpc":"2.0","id":30,"method":"tools/call","params":{"name":"switch_source","arguments":{"name":"SourceOne"}}}"#)
        check(switchToVisible?["result"]?["isError"]?.boolValue != true && manager.activeVault?.name == "SourceOne", "switch_source from hidden vault to visible SourceOne must succeed")

        let visibleVaultInfo = callJSON(#"{"jsonrpc":"2.0","id":31,"method":"tools/call","params":{"name":"get_vault_info","arguments":{}}}"#)
        let visibleVaultInfoText = visibleVaultInfo?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(visibleVaultInfo?["result"]?["isError"]?.boolValue != true && visibleVaultInfoText.contains("SourceOne"), "get_vault_info must succeed after switching to visible SourceOne")

        let switchBackHidden = callJSON(#"{"jsonrpc":"2.0","id":32,"method":"tools/call","params":{"name":"switch_source","arguments":{"name":"SourceTwo"}}}"#)
        let switchBackErr = switchBackHidden?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(
            switchBackHidden?["result"]?["isError"]?.boolValue == true
                && switchBackErr == "Connected Source 'SourceTwo' was not found."
                && manager.activeVault?.name == "SourceOne",
            "switch_source back to hidden SourceTwo must still fail with not found"
        )
    }

    static func testNoteEncryptionEngineAndPrivacyBoundaries() {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("textra-enc-tests-\(UUID().uuidString)", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("AppSupport", isDirectory: true)
        let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)
        let vaultDir = tempRoot.appendingPathComponent("Vault", isDirectory: true)
        try? fm.createDirectory(at: vaultDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        let plaintext = """
        ---
        status: confidential
        ---
        # Секретная заметка 🔐

        SuperSecretToken_9981 #private-tag
        - [ ] Hidden encrypted task
        """

        // 1. Default 600,000-iteration encrypt -> detect -> parse -> hint -> decrypt round-trip
        do {
            let sealed = try NoteEncryptionEngine.encrypt(
                plaintext: plaintext,
                password: "CorrectHorseBattery99!",
                hint: "First horse battery"
            )
            check(NoteEncryptionEngine.isEncryptedMarkdown(sealed.markdown), "Encrypted output must be detected as encrypted Markdown")
            check(!sealed.markdown.contains("SuperSecretToken_9981"), "Encrypted .md on disk must never contain plaintext")
            check(NoteEncryptionEngine.extractHint(from: sealed.markdown) == "First horse battery", "extractHint must read unencrypted YAML hint")

            let parsed = try NoteEncryptionEngine.parseEnvelope(from: sealed.markdown)
            check(parsed.envelope.iterations == NoteEncryptionEngine.defaultIterations, "Default encryption must use 600,000 PBKDF2 iterations")

            let decrypted = try NoteEncryptionEngine.decrypt(rawText: sealed.markdown, password: "CorrectHorseBattery99!")
            check(decrypted.plaintext == plaintext, "Decrypted text must match original UTF-8/Cyrillic/Emoji plaintext exactly")

            // Fresh nonce on re-encryption with derived key
            let reSealed = try NoteEncryptionEngine.encryptWithDerivedKey(
                plaintext: plaintext + "\nUpdated line.",
                key: sealed.key,
                salt: sealed.salt,
                iterations: sealed.iterations,
                hint: "First horse battery"
            )
            let reparsed = try NoteEncryptionEngine.parseEnvelope(from: reSealed)
            check(reparsed.envelope.nonce != parsed.envelope.nonce, "Each save must produce a fresh 12-byte random nonce")
            let reDecrypted = try NoteEncryptionEngine.decrypt(rawText: reSealed, password: "CorrectHorseBattery99!")
            check(reDecrypted.plaintext.contains("Updated line."), "Re-encrypted envelope must decrypt to updated plaintext")

            // Wrong password rejection
            var wrongFailed = false
            do {
                _ = try NoteEncryptionEngine.decrypt(rawText: sealed.markdown, password: "WrongPassword")
            } catch NoteEncryptionError.wrongPasswordOrCorrupted {
                wrongFailed = true
            }
            check(wrongFailed, "Wrong password must fail with wrongPasswordOrCorrupted")

            // Tampered GCM tag rejection (keeps valid 16-byte Base64 length)
            let origTag = reparsed.envelope.tag
            let replacementChar = origTag.first == "A" ? "B" : "A"
            let mutatedTag = replacementChar + String(origTag.dropFirst())
            let broken = reSealed.replacingOccurrences(of: "\"tag\" : \"\(origTag)\"", with: "\"tag\" : \"\(mutatedTag)\"")
            var tamperFailed = false
            do {
                _ = try NoteEncryptionEngine.decrypt(rawText: broken, password: "CorrectHorseBattery99!")
            } catch NoteEncryptionError.wrongPasswordOrCorrupted {
                tamperFailed = true
            }
            check(tamperFailed, "Tampered GCM tag must fail authentication")
        } catch {
            check(false, "Encryption engine round-trip threw unexpected error: \(error)")
        }

        // 2. Offline HTML decryptor check
        let offlineHTML = NoteEncryptionEngine.generateOfflineDecryptorHTML()
        check(
            offlineHTML.contains("<!DOCTYPE html>") && offlineHTML.contains("PBKDF2") && offlineHTML.contains("AES-GCM") && offlineHTML.contains("textra-encrypted"),
            "Offline HTML decryptor must include WebCrypto PBKDF2 and AES-GCM support"
        )

        // 3. RAM Session Store expiry & folder path migration
        let store = EncryptedNoteSessionStore()
        if let fastSealed = try? NoteEncryptionEngine.encrypt(plaintext: "test", password: "pw", iterations: 10_000) {
            let oldTime = Date(timeIntervalSinceNow: -2000)
            store.unlock(relativePath: "Folder/A.md", key: fastSealed.key, salt: fastSealed.salt, iterations: 10_000, now: oldTime)
            store.handlePathChange(from: "Folder", to: "Renamed")
            check(store.isUnlocked("Renamed/A.md") && !store.isUnlocked("Folder/A.md"), "Session store must migrate unlocked path on folder rename")
            let expired = store.lockExpiredSessions(timeoutMinutes: 15)
            check(expired == ["Renamed/A.md"] && !store.isUnlocked("Renamed/A.md"), "Expired session must auto-lock")
        }

        // 4. Zero-leak integration across VaultLinkIndex, SQLiteFTSIndex, replaceInVault, and FileRecoveryStore
        let suiteName = "textra.enc.vault.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let settings = AppSettings(defaults: defaults, storageDirectoryOverride: storageDir)
        let manager = VaultManager(defaults: defaults, fileManager: fm, cacheDirectoryOverride: cacheDir)

        guard let fastSealed = try? NoteEncryptionEngine.encrypt(plaintext: plaintext, password: "pw", hint: "hint", iterations: 10_000) else {
            check(false, "Fast test encryption failed")
            return
        }
        try? "Plaintext SearchTokenVisible\n".write(to: vaultDir.appendingPathComponent("Public.md"), atomically: true, encoding: .utf8)
        try? fastSealed.markdown.write(to: vaultDir.appendingPathComponent("TopSecretNote.md"), atomically: true, encoding: .utf8)

        do {
            try manager.openVault(at: vaultDir, syntax: settings.syntaxExtensions)
        } catch {
            check(false, "Failed to open encrypted test vault: \(error)")
            return
        }

        if let vaultID = manager.activeVault?.id {
            manager.recoveryStore.captureSnapshotIfNeeded(vaultID: vaultID, relativePath: "TopSecretNote.md", content: plaintext, force: true)
            check(!manager.recoveryStore.listSnapshots(vaultID: vaultID, relativePath: "TopSecretNote.md").isEmpty, "Pre-condition: snapshot exists before purge")
            manager.purgeRecoverySnapshots(relativePath: "TopSecretNote.md")
            check(manager.recoveryStore.listSnapshots(vaultID: vaultID, relativePath: "TopSecretNote.md").isEmpty, "purgeRecoverySnapshots must delete prior plaintext snapshots")
        }

        let indexedStub = manager.linkIndex.entriesByPath["TopSecretNote.md"]
        check(indexedStub?.isEncrypted == true && (indexedStub?.tags.isEmpty ?? false) && (indexedStub?.tasks.isEmpty ?? false), "Encrypted note index entry must be an empty metadata stub")
        check(manager.linkIndex.search(query: "SuperSecretToken_9981").isEmpty, "Standard search must never match encrypted body")
        check(manager.linkIndex.search(query: "TopSecretNote").isEmpty, "Standard search must exclude encrypted titles by default")
        check(manager.linkIndex.search(query: "TopSecretNote", includeEncryptedTitles: true).contains(where: { $0.relativePath == "TopSecretNote.md" }), "QuickSwitcher search with includeEncryptedTitles must find title only")

        if let summary = try? manager.replaceInVault(find: "textra", replacement: "BROKEN", isRegex: false, caseSensitive: false, targetRelativePath: nil, syntax: settings.syntaxExtensions) {
            check(summary.filesModified == 0, "Vault-wide replace must skip encrypted .md envelopes")
        }
        let diskAfterReplace = (try? manager.readNote(relativePath: "TopSecretNote.md").rawText) ?? ""
        check(NoteEncryptionEngine.isEncryptedMarkdown(diskAfterReplace), "Encrypted envelope must remain intact after replaceInVault")
    }

    static func testMCPGranularPathScopesAndEncryptedNotePolicies() {
        let fm = FileManager.default
        let tempRoot = fm.temporaryDirectory.appendingPathComponent("textra-mcp-scope-tests-\(UUID().uuidString)", isDirectory: true)
        let storageDir = tempRoot.appendingPathComponent("AppSupport", isDirectory: true)
        let cacheDir = tempRoot.appendingPathComponent("Cache", isDirectory: true)
        let vaultDir = tempRoot.appendingPathComponent("Vault", isDirectory: true)
        try? fm.createDirectory(at: vaultDir.appendingPathComponent("TitleOnlyFolder", isDirectory: true), withIntermediateDirectories: true)
        try? fm.createDirectory(at: vaultDir.appendingPathComponent("GuardedFolder", isDirectory: true), withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempRoot) }

        // 1. Legacy JSON migration + Folder vs File precision matching
        let legacyJSON = """
        {
          "port": 27124,
          "blockedFolderPrefixes": ["SecretFolder"],
          "allowedWriteFolderPrefixes": ["Inbox"]
        }
        """
        if let decoded = try? JSONDecoder().decode(MCPBridgeSettings.self, from: Data(legacyJSON.utf8)) {
            check(decoded.blockedScopeRules == [MCPPathScopeRule(path: "SecretFolder", kind: .folder)], "Legacy blockedFolderPrefixes must migrate to .folder rules")
            check(decoded.allowedWriteScopeRules == [MCPPathScopeRule(path: "Inbox", kind: .folder)], "Legacy allowedWriteFolderPrefixes must migrate to .folder rules")
        } else {
            check(false, "Failed to decode legacy MCPBridgeSettings JSON")
        }

        let fileRule = MCPPathScopeRule(path: "Notes/OnlyThisFile.md", kind: .file)
        check(fileRule.matches("Notes/OnlyThisFile.md"), "Exact .file rule must match itself")
        check(!fileRule.matches("Notes/Other.md"), "Exact .file rule must not match sibling files")
        check(!fileRule.matches("Notes/OnlyThisFile.md/child"), "Exact .file rule must not match prefix children")

        let folderRule = MCPPathScopeRule(path: "Guarded", kind: .folder)
        check(folderRule.matches("Guarded/Sub/A.md") && !folderRule.matches("GuardedOther/A.md"), ".folder rule must match subtree only")

        // 2. Setup live vault with regular, title-only, guarded-write, and encrypted notes
        try? "# Public Note\nOpen body.\n".write(to: vaultDir.appendingPathComponent("Public.md"), atomically: true, encoding: .utf8)
        try? "# Title Only File\nSecret TitleOnlyBodyToken.\n".write(to: vaultDir.appendingPathComponent("TitleOnlyNote.md"), atomically: true, encoding: .utf8)
        try? "# In Title Folder\nSecret FolderBodyToken.\n".write(to: vaultDir.appendingPathComponent("TitleOnlyFolder/Item.md"), atomically: true, encoding: .utf8)
        try? "# Guarded File\nOriginal Guarded Text.\n".write(to: vaultDir.appendingPathComponent("GuardedNote.md"), atomically: true, encoding: .utf8)

        guard let encSealed = try? NoteEncryptionEngine.encrypt(
            plaintext: "# Encrypted Diary\nDiarySecret_77.\n",
            password: "VaultPass42",
            hint: "Answer 42",
            iterations: 10_000
        ) else {
            check(false, "Failed to encrypt test fixture note")
            return
        }
        try? encSealed.markdown.write(to: vaultDir.appendingPathComponent("EncryptedDiary.md"), atomically: true, encoding: .utf8)

        let suiteName = "textra.mcpscope.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!
        defaults.removePersistentDomain(forName: suiteName)
        let settings = AppSettings(defaults: defaults, storageDirectoryOverride: storageDir)
        settings.setPlugin(.mcpBridge, enabled: true)
        settings.mcpBridgeSettings.permissionMode = .fullReadWrite
        settings.mcpBridgeSettings.allowTrashDeletion = true
        settings.mcpBridgeSettings.titleOnlyScopeRules = [
            MCPPathScopeRule(path: "TitleOnlyNote.md", kind: .file),
            MCPPathScopeRule(path: "TitleOnlyFolder", kind: .folder)
        ]
        settings.mcpBridgeSettings.confirmWriteScopeRules = [
            MCPPathScopeRule(path: "GuardedNote.md", kind: .file),
            MCPPathScopeRule(path: "GuardedFolder", kind: .folder)
        ]
        settings.mcpBridgeSettings.encryptedNotesPolicy = .invisible

        let manager = VaultManager(defaults: defaults, fileManager: fm, cacheDirectoryOverride: cacheDir)
        do {
            try manager.openVault(at: vaultDir, syntax: settings.syntaxExtensions)
        } catch {
            check(false, "Failed to open scope test vault: \(error)")
            return
        }

        final class ApprovalRecorder: @unchecked Sendable {
            var requests: [MCPApprovalRequest] = []
            var nextDecision: MCPApprovalDecision = .deny(reason: "Denied by test")
        }
        let recorder = ApprovalRecorder()
        let adapter = CoreMCPVaultAdapter(appSettings: settings, vaultManager: manager)
        adapter.removeDirectlyInTests = true
        adapter.approvalHandler = { req in
            recorder.requests.append(req)
            return recorder.nextDecision
        }
        let handler = MCPProtocolHandler(adapter: adapter)

        func callJSON(_ json: String) -> MCPJSONValue? {
            let outcome = runAsyncSync {
                await handler.handleHTTPBody(Data(json.utf8))
            }
            guard case .jsonResponse(_, let data) = outcome else { return nil }
            return try? JSONDecoder().decode(MCPJSONValue.self, from: data)
        }

        // 3. Title-Only enforcement
        let listInvisibleResp = callJSON(#"{"jsonrpc":"2.0","id":1,"method":"tools/call","params":{"name":"list_files","arguments":{}}}"#)
        let listInvisibleText = listInvisibleResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(listInvisibleText.contains("TitleOnlyNote.md") && listInvisibleText.contains("\"access\" : \"title_only\""), "Title-only file must appear in list_files with access='title_only'")
        check(!listInvisibleText.contains("EncryptedDiary.md"), "Invisible encrypted note must be hidden from list_files")

        let readTitleOnly = callJSON(#"{"jsonrpc":"2.0","id":2,"method":"tools/call","params":{"name":"read_note","arguments":{"relative_path":"TitleOnlyNote.md"}}}"#)
        let grepTitleOnly = callJSON(#"{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"grep_vault","arguments":{"pattern":"TitleOnlyBodyToken"}}}"#)
        let searchTitleOnly = callJSON(#"{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"search_notes","arguments":{"query":"TitleOnlyBodyToken"}}}"#)
        check(readTitleOnly?["result"]?["isError"]?.boolValue == true, "read_note must deny title-only file")
        check(!(grepTitleOnly?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? "").contains("TitleOnlyNote.md"), "grep_vault must skip title-only files")
        check(!(searchTitleOnly?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? "").contains("TitleOnlyNote.md"), "search_notes must exclude title-only content")

        adapter.activeSnapshotOverride = ("TitleOnlyNote.md", .markdown, "Secret TitleOnlyBodyToken", false)
        let activeTitleOnly = callJSON(#"{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"get_active_note","arguments":{}}}"#)
        let activeTitleOnlyText = activeTitleOnly?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(activeTitleOnlyText.contains("title_only") && !activeTitleOnlyText.contains("TitleOnlyBodyToken"), "get_active_note must omit body content for title-only files")
        adapter.activeSnapshotOverride = nil

        // 4. Confirm-Before-Modifying enforcement (.file & .folder)
        let readGuarded = callJSON(#"{"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"read_note","arguments":{"relative_path":"GuardedNote.md"}}}"#)
        check(readGuarded?["result"]?["isError"]?.boolValue != true && recorder.requests.isEmpty, "read_note on confirm-write file must succeed without confirmation popup")

        recorder.nextDecision = .deny(reason: "User clicked Deny")
        let updateDenied = callJSON(#"{"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"update_note","arguments":{"relative_path":"GuardedNote.md","content":"Tampered"}}}"#)
        check(updateDenied?["result"]?["isError"]?.boolValue == true && recorder.requests.last?.reason == .confirmWriteScope, "Denied write confirmation must fail without modifying disk")
        check((try? manager.readNote(relativePath: "GuardedNote.md").rawText.contains("Original Guarded Text.")) == true, "Denied confirm-write must leave disk unchanged")

        recorder.nextDecision = .allow(password: nil)
        let updateAllowed = callJSON(##"{"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"update_note","arguments":{"relative_path":"GuardedNote.md","content":"# Guarded File\nApproved Edit.\n"}}}"##)
        check(updateAllowed?["result"]?["isError"]?.boolValue != true && (try? manager.readNote(relativePath: "GuardedNote.md").rawText.contains("Approved Edit.")) == true, "Allowed write confirmation must update file")

        // 5. Encrypted Notes 3 MCP policies
        let encInvisibleRead = callJSON(#"{"jsonrpc":"2.0","id":9,"method":"tools/call","params":{"name":"read_note","arguments":{"relative_path":"EncryptedDiary.md"}}}"#)
        check(encInvisibleRead?["result"]?["isError"]?.boolValue == true, "Invisible encrypted note read must be denied")

        settings.mcpBridgeSettings.encryptedNotesPolicy = .titlesOnly
        let listTitlesResp = callJSON(#"{"jsonrpc":"2.0","id":10,"method":"tools/call","params":{"name":"list_files","arguments":{}}}"#)
        let listTitlesText = listTitlesResp?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        let readTitlesOnlyEnc = callJSON(#"{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"read_note","arguments":{"relative_path":"EncryptedDiary.md"}}}"#)
        check(listTitlesText.contains("EncryptedDiary.md") && listTitlesText.contains("\"is_encrypted\" : true"), "titlesOnly policy must expose filename + is_encrypted")
        check(readTitlesOnlyEnc?["result"]?["isError"]?.boolValue == true, "titlesOnly policy must block reading encrypted note content")

        settings.mcpBridgeSettings.encryptedNotesPolicy = .askOnRequest
        recorder.requests.removeAll()
        recorder.nextDecision = .deny(reason: "Denied by user")
        let encAskDeny = callJSON(#"{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"read_note","arguments":{"relative_path":"EncryptedDiary.md"}}}"#)
        check(encAskDeny?["result"]?["isError"]?.boolValue == true && recorder.requests.last?.reason == .encryptedNoteAccess && recorder.requests.last?.needsPasswordToUnlock == true, "askOnRequest must prompt with needsPasswordToUnlock=true and honor deny")

        recorder.nextDecision = .allow(password: "WrongPass")
        let encAskWrongPw = callJSON(#"{"jsonrpc":"2.0","id":13,"method":"tools/call","params":{"name":"read_note","arguments":{"relative_path":"EncryptedDiary.md"}}}"#)
        check(encAskWrongPw?["result"]?["isError"]?.boolValue == true, "askOnRequest must reject incorrect password")

        recorder.nextDecision = .allow(password: "VaultPass42")
        let encAskReadOK = callJSON(#"{"jsonrpc":"2.0","id":14,"method":"tools/call","params":{"name":"read_note","arguments":{"relative_path":"EncryptedDiary.md"}}}"#)
        let encAskReadText = encAskReadOK?["result"]?["content"]?.arrayValue?.first?["text"]?.stringValue ?? ""
        check(encAskReadOK?["result"]?["isError"]?.boolValue != true && encAskReadText.contains("DiarySecret_77."), "askOnRequest with valid password must return decrypted note content")

        let encAskWriteOK = callJSON(##"{"jsonrpc":"2.0","id":15,"method":"tools/call","params":{"name":"update_note","arguments":{"relative_path":"EncryptedDiary.md","content":"# Encrypted Diary\nAI Approved Addition.\n"}}}"##)
        check(encAskWriteOK?["result"]?["isError"]?.boolValue != true, "askOnRequest write with valid password must succeed")

        let encryptedOnDiskAfterWrite = (try? manager.readNote(relativePath: "EncryptedDiary.md").rawText) ?? ""
        check(NoteEncryptionEngine.isEncryptedMarkdown(encryptedOnDiskAfterWrite) && !encryptedOnDiskAfterWrite.contains("AI Approved Addition."), "MCP write to encrypted note must store re-encrypted ciphertext on disk")
        if let decryptedUpdated = try? NoteEncryptionEngine.decrypt(rawText: encryptedOnDiskAfterWrite, password: "VaultPass42") {
            check(decryptedUpdated.plaintext.contains("AI Approved Addition."), "Re-encrypted disk note must decrypt to the AI update")
        } else {
            check(false, "Re-encrypted note after MCP write failed to decrypt")
        }
        if let vaultID = manager.activeVault?.id {
            check(manager.recoveryStore.listSnapshots(vaultID: vaultID, relativePath: "EncryptedDiary.md").isEmpty, "MCP write to encrypted note must NEVER capture plaintext recovery snapshots")
        }
    }

    static func testVaultExternalChangeEvaluatorAndConflictPaths() {
        check(VaultExternalChangeEvaluator.isIgnoredPath(".git/index"), ".git must be ignored by watcher")
        check(VaultExternalChangeEvaluator.isIgnoredPath(".textra/cache.json"), ".textra must be ignored by watcher")
        check(VaultExternalChangeEvaluator.isIgnoredPath("Notes/.DS_Store"), ".DS_Store must be ignored by watcher")
        check(VaultExternalChangeEvaluator.isIgnoredPath("Notes/Draft.md.swp"), "Swap files must be ignored by watcher")
        check(!VaultExternalChangeEvaluator.isIgnoredPath("Projects/Plan.md"), "Regular Markdown note must not be ignored")

        let evaluator = VaultExternalChangeEvaluator()
        let t0 = Date(timeIntervalSince1970: 1_700_000_000)
        evaluator.recordInternalWrite(relativePath: "Projects/Plan.md", at: t0)

        let suppressedBatch = evaluator.filterExternalPaths(
            ["Projects/Plan.md", "Projects/ExternalEdit.md", ".git/HEAD"],
            at: t0.addingTimeInterval(0.4),
            graceInterval: 1.5
        )
        check(!suppressedBatch.changedRelativePaths.contains("Projects/Plan.md"), "Recent internal write must be suppressed within grace interval")
        check(suppressedBatch.changedRelativePaths.contains("Projects/ExternalEdit.md"), "External edit must pass through")
        check(!suppressedBatch.changedRelativePaths.contains(".git/HEAD"), "Ignored path must be stripped from batch")

        let expiredBatch = evaluator.filterExternalPaths(
            ["Projects/Plan.md"],
            at: t0.addingTimeInterval(2.5),
            graceInterval: 1.5
        )
        check(expiredBatch.changedRelativePaths.contains("Projects/Plan.md"), "Change after grace interval must trigger external reload")

        let hashA = ExternalConflictHelper.sha256Hex(ofUTF8: "Hello World")
        let hashB = ExternalConflictHelper.sha256Hex(ofUTF8: "Hello World!")
        check(hashA.count == 64 && hashA != hashB, "SHA-256 hex digest must be 64 chars and change when content changes")

        let copyPath = ExternalConflictHelper.conflictCopyPath(for: "Folder/Daily Note.md", date: t0)
        check(copyPath.hasPrefix("Folder/Daily Note (Conflict ") && copyPath.hasSuffix(").md"), "Conflict copy path must preserve folder and extension: \(copyPath)")
    }

    static func testNoteHTMLExporterMathMLMermaidAndPrintOptions() {
        let tempVault = FileManager.default.temporaryDirectory
            .appendingPathComponent("textra_export_test_\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempVault, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempVault) }

        // Minimal 1x1 PNG bytes for offline base64 image embedding check.
        let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO7Z0sQAAAAASUVORK5CYII="
        if let pngData = Data(base64Encoded: pngBase64) {
            try? pngData.write(to: tempVault.appendingPathComponent("pixel.png"))
        }

        let md = ##"""
        ---
        author: Alice
        status: Published
        ---
        # Architecture Overview

        Inline fraction $\frac{a+b}{c}$ and root $\sqrt{x^2 + 1}$.

        $$
        \begin{pmatrix} 1 & 2 \\ 3 & 4 \end{pmatrix}
        $$

        > [!tip] Offline Ready
        > Exported HTML uses zero remote assets.

        ![[pixel.png|120]]

        ```mermaid
        flowchart LR
            A[Source] --> B[PDF]
        ```

        ```mermaid
        sequenceDiagram
            User->>Textra: Export
            Textra-->>User: Done
        ```

        ```mermaid
        stateDiagram-v2
            Draft --> Published: Release
        ```

        ```mermaid
        pie title Formats
            "PDF": 70
            "HTML": 30
        ```

        ```mermaid
        mindmap
            root((Textra))
                Offline
                Native
        ```

        ```mermaid
        gantt
            title Roadmap
            section Core
            Export :done, 3d
        ```
        """##

        let opts = NoteExportOptions(
            themeMode: .lightPrint,
            pageSize: .letter,
            includeTitle: true,
            includeFrontmatter: true,
            includeTableOfContents: true,
            includePageNumbers: true,
            inlineLocalImages: true
        )
        let html = NoteHTMLExporter.exportHTML(
            title: "Architecture Spec",
            rawMarkdown: md,
            relativePath: "Architecture Spec.md",
            options: opts,
            vaultRootURL: tempVault,
            allVaultFiles: ["Architecture Spec.md", "pixel.png"]
        )

        check(html.contains("size: Letter;"), "Export CSS must honor Letter page size")
        check(html.contains("counter(page)"), "Export CSS must include page numbers when enabled")
        check(html.contains("<section class=\"frontmatter-card\">") && html.contains("Alice"), "Export HTML must include frontmatter table when enabled")
        check(html.contains("<nav class=\"toc-card\">") && html.contains("Architecture Overview"), "Export HTML must include Table of Contents when enabled")
        check(html.contains("<mfrac>") && html.contains("<msqrt>") && html.contains("<mtable>"), "LaTeX math must convert to W3C MathML")
        check(html.contains("data:image/png;base64,\(pngBase64)"), "Local vault image must be embedded as base64 data URI")

        // Count rendered Mermaid SVGs (6 diagrams).
        let svgCount = html.components(separatedBy: "<figure class=\"mermaid-diagram\">").count - 1
        check(svgCount == 6, "Expected 6 inline Mermaid SVG diagrams, got \(svgCount)")
        check(!html.contains("http://cdn") && !html.contains("https://cdn"), "Offline export must never inject remote CDN scripts")
    }

    static func testTextraURLRouterParsingAndSecurityGuards() {
        let openURL = TextraURLRouter.makeOpenURL(
            vaultName: "Work Vault",
            relativePath: "Projects/Roadmap.md",
            heading: "Phase 2"
        )
        check(openURL != nil, "makeOpenURL must build valid textra://open URL")
        if let openURL {
            switch TextraURLRouter.parse(openURL) {
            case .success(.open(let vault, let file, let heading, _)):
                check(vault == "Work Vault" && file == "Projects/Roadmap.md" && heading == "Phase 2", "Open URL round-trip mismatch")
            default:
                check(false, "Expected .open action from makeOpenURL")
            }
        }

        if let searchURL = URL(string: "textra://search?query=encryption") {
            switch TextraURLRouter.parse(searchURL) {
            case .success(.search(_, let q)):
                check(q == "encryption", "Search query mismatch")
            default:
                check(false, "Expected .search action")
            }
        }

        if let dailyRead = URL(string: "textra://daily") {
            if case .success(let act) = TextraURLRouter.parse(dailyRead) {
                check(!act.isWriteAction, "Plain textra://daily must not be treated as a write action")
            } else {
                check(false, "Expected .daily action")
            }
        }

        if let dailyAppend = URL(string: "textra://daily?append=-%20Buy%20milk&heading=Tasks") {
            if case .success(let act) = TextraURLRouter.parse(dailyAppend) {
                check(act.isWriteAction, "textra://daily?append=... must be classified as write action")
            } else {
                check(false, "Expected .daily append action")
            }
        }

        if let appendURL = URL(string: "textra://append?file=Inbox/Log.md&content=Entry") {
            if case .success(let act) = TextraURLRouter.parse(appendURL) {
                check(act.isWriteAction, "textra://append must be classified as write action")
            } else {
                check(false, "Expected .append action")
            }
        }

        // Security checks: traversal, absolute path, restricted folders.
        if let traversal = URL(string: "textra://open?file=../../etc/passwd") {
            if case .failure(.unsafePath) = TextraURLRouter.parse(traversal) {} else {
                check(false, "Path traversal via .. must be rejected")
            }
        }
        if let gitSecret = URL(string: "textra://append?file=.git/config&content=evil") {
            if case .failure(.unsafePath) = TextraURLRouter.parse(gitSecret) {} else {
                check(false, "Restricted .git path must be rejected")
            }
        }
        check(TextraURLRouter.sanitizeRelativePath("/etc/hosts") == nil, "Leading slash must be rejected")
        check(TextraURLRouter.sanitizeRelativePath(".textra/recovery.json") == nil, ".textra internal path must be rejected")
    }

    static func testSpotlightDescriptorPrivacyAndIdentifiers() {
        let vaultID = UUID()
        let encoded = SpotlightIdentifierCodec.encode(vaultID: vaultID, relativePath: "Archive/2026/Meeting & Notes.md")
        let decoded = SpotlightIdentifierCodec.decode(encoded)
        check(decoded?.vaultID == vaultID && decoded?.relativePath == "Archive/2026/Meeting & Notes.md", "Spotlight identifier codec must round-trip relative paths accurately")

        var vis = VaultVisibilityConfig()
        vis.addManualHiddenPath("Private", forVaultID: vaultID.uuidString)

        // 1. Visible unencrypted note must produce a clean descriptor.
        let normal = SpotlightDescriptorBuilder.build(
            vaultID: vaultID,
            relativePath: "Projects/Design.md",
            title: "Design",
            rawText: "---\nowner: Alice\n---\n# Architecture\nSee [[Roadmap|the roadmap]] for **details**.\n",
            tags: ["architecture"],
            isEncrypted: false,
            modifiedAt: Date(),
            visibilityConfig: vis
        )
        check(normal != nil, "Visible unencrypted note must build a Spotlight descriptor")
        check(normal?.plainTextBody.contains("Architecture") == true && normal?.plainTextBody.contains("the roadmap") == true, "Spotlight plainTextBody should preserve readable text")
        check(!(normal?.plainTextBody.contains("owner: Alice") == true), "Spotlight plainTextBody should strip YAML frontmatter delimiters/noise cleanly")

        // 2. Encrypted flag OR encrypted disk envelope must NEVER produce a descriptor (not even title).
        let encFlagged = SpotlightDescriptorBuilder.build(
            vaultID: vaultID,
            relativePath: "Secrets/Diary.md",
            title: "Diary",
            rawText: "Decrypted text must never index when encrypted flag is set",
            isEncrypted: true,
            visibilityConfig: vis
        )
        check(encFlagged == nil, "Encrypted note must return nil Spotlight descriptor")

        if let sealed = try? NoteEncryptionEngine.encrypt(plaintext: "TopSecret_SpotlightTest", password: "pw", hint: nil) {
            let encEnvelope = SpotlightDescriptorBuilder.build(
                vaultID: vaultID,
                relativePath: "Secrets/Diary2.md",
                title: "Diary2",
                rawText: sealed.markdown,
                isEncrypted: false,
                visibilityConfig: vis
            )
            check(encEnvelope == nil, "Encrypted envelope markdown must return nil Spotlight descriptor")
        }

        // 3. Hidden path by Vault Visibility Rules must return nil.
        let hidden = SpotlightDescriptorBuilder.build(
            vaultID: vaultID,
            relativePath: "Private/HiddenNote.md",
            title: "HiddenNote",
            rawText: "Hidden body text",
            isEncrypted: false,
            visibilityConfig: vis
        )
        check(hidden == nil, "Path hidden by Vault Visibility rules must return nil Spotlight descriptor")
    }

    static func testVoiceAssetClassificationAndMarkdownFormatting() {
        check(VaultFileKind.classify(url: URL(fileURLWithPath: "/vault/Attachments/voice-20261208.m4a"), isDirectory: false) == .audio, ".m4a must classify as .audio")
        check(VaultFileKind.classify(url: URL(fileURLWithPath: "/vault/Audio/clip.mp3"), isDirectory: false) == .audio, ".mp3 must classify as .audio")
        check(VaultAssetResolver.isAudioPath("Attachments/voice-1.m4a"), "isAudioPath must recognize .m4a")
        check(VaultAssetResolver.isMediaAssetPath("Attachments/voice-1.wav"), "isMediaAssetPath must include .wav audio assets")

        let filename = VoiceNoteMarkdownFormatter.makeAudioFilename(date: Date(timeIntervalSince1970: 1_700_000_000))
        check(filename.hasPrefix("voice-") && filename.hasSuffix(".m4a"), "Generated voice filename must end in .m4a")

        let voiceBlock = VoiceNoteMarkdownFormatter.formatMarkdownInsertion(
            mode: .audioAndTranscript,
            audioRelativePath: "Attachments/\(filename)",
            transcript: "Finish Milestone 5 verification.",
            recordedAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        check(voiceBlock.contains("![[Attachments/\(filename)]]") && voiceBlock.contains("Finish Milestone 5 verification."), "Voice Note insertion must embed audio and transcript")

        let dictationBlock = VoiceNoteMarkdownFormatter.formatMarkdownInsertion(
            mode: .transcriptOnly,
            audioRelativePath: "Attachments/\(filename)",
            transcript: "  Pure dictated text.  "
        )
        check(dictationBlock == "Pure dictated text." && !dictationBlock.contains("![["), "Transcript-only mode must omit audio embed")

        let smartOpt = VoiceLanguageOption(engineKind: .smart, localeIdentifier: "en-US", displayName: "English (US)")
        let stdOpt = VoiceLanguageOption(engineKind: .standard, localeIdentifier: "ru-RU", displayName: "Russian (Russia)")
        check(smartOpt.id == "smart::en-US" && stdOpt.id == "standard::ru-RU", "VoiceLanguageOption IDs must namespace smart vs standard cleanly")
    }

    static func testLocalizableCatalogIntegrity() {
        let runnerURL = URL(fileURLWithPath: #filePath)
        let repoRootURL = runnerURL.deletingLastPathComponent().deletingLastPathComponent()
        let xcstringsURL = repoRootURL.appendingPathComponent("Textra/Resources/Localizable.xcstrings")

        guard let data = try? Data(contentsOf: xcstringsURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let sourceLang = json["sourceLanguage"] as? String,
              let strings = json["strings"] as? [String: Any] else {
            check(false, "Unable to parse Localizable.xcstrings JSON at \(xcstringsURL.path)")
            return
        }

        check(sourceLang == "en", "Expected sourceLanguage == 'en', got '\(sourceLang)'")
        check(strings.count >= 500, "Expected canonical catalog with >=500 semantic keys, got \(strings.count)")

        let keyRegex = try! NSRegularExpression(pattern: "^[a-z][a-zA-Z0-9]*(\\.[a-zA-Z0-9]+)+$")
        for (key, rawEntry) in strings {
            let range = NSRange(key.startIndex..<key.endIndex, in: key)
            let isSemantic = keyRegex.firstMatch(in: key, range: range) != nil
            check(isSemantic, "Invalid non-semantic localization key '\(key)'")

            guard let entry = rawEntry as? [String: Any],
                  let locs = entry["localizations"] as? [String: Any],
                  locs.keys.sorted() == ["en"],
                  let enDict = locs["en"] as? [String: Any],
                  let unit = enDict["stringUnit"] as? [String: Any],
                  let value = unit["value"] as? String,
                  !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                check(false, "Key '\(key)' must contain only non-empty 'en' localization")
                continue
            }
        }

        // Verify every L10n.tr / L10n.fmt / String(localized:) key across Textra/ exists in Localizable.xcstrings.
        let textraDir = repoRootURL.appendingPathComponent("Textra")
        if let enumerator = FileManager.default.enumerator(at: textraDir, includingPropertiesForKeys: nil) {
            let callRegex = try! NSRegularExpression(pattern: #"(?:L10n\.(?:tr|fmt)|String\(localized:)\(\s*"([^"]+)""#)
            for case let fileURL as URL in enumerator where fileURL.pathExtension == "swift" {
                guard let contents = try? String(contentsOf: fileURL, encoding: .utf8) else { continue }
                let nsRange = NSRange(contents.startIndex..<contents.endIndex, in: contents)
                for match in callRegex.matches(in: contents, range: nsRange) {
                    if let keyRange = Range(match.range(at: 1), in: contents) {
                        let refKey = String(contents[keyRange])
                        check(strings[refKey] != nil, "Referenced localization key '\(refKey)' missing from Localizable.xcstrings (\(fileURL.lastPathComponent))")
                    }
                }
            }
        }
    }

    static func testQuickViewerSupportAndImporter() {
        let fm = FileManager.default
        let tempBase = fm.temporaryDirectory.appendingPathComponent("TextraQVTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempBase) }

        let activeVaultURL = tempBase.appendingPathComponent("Vault", isDirectory: true)
        let adjacentVaultURL = tempBase.appendingPathComponent("Vault2", isDirectory: true)
        let otherSavedVaultURL = tempBase.appendingPathComponent("WorkVault", isDirectory: true)
        let externalDirURL = tempBase.appendingPathComponent("DesktopNotes", isDirectory: true)

        try? fm.createDirectory(at: activeVaultURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: adjacentVaultURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: otherSavedVaultURL, withIntermediateDirectories: true)
        try? fm.createDirectory(at: externalDirURL, withIntermediateDirectories: true)

        // 1. Supported extension classification & directory rejection
        let mdURL = externalDirURL.appendingPathComponent("Draft.md")
        let markdownURL = externalDirURL.appendingPathComponent("Guide.MARKDOWN")
        let canvasURL = externalDirURL.appendingPathComponent("Board.canvas")
        let sketchURL = externalDirURL.appendingPathComponent("Diagram.textrasketch")
        let txtURL = externalDirURL.appendingPathComponent("Plain.txt")
        let dirWithMdExt = externalDirURL.appendingPathComponent("FakeFolder.md", isDirectory: true)
        try? fm.createDirectory(at: dirWithMdExt, withIntermediateDirectories: true)

        try? "# Draft".write(to: mdURL, atomically: true, encoding: .utf8)
        try? "# Guide".write(to: markdownURL, atomically: true, encoding: .utf8)
        try? "{}".write(to: canvasURL, atomically: true, encoding: .utf8)
        try? "{}".write(to: sketchURL, atomically: true, encoding: .utf8)
        try? "txt".write(to: txtURL, atomically: true, encoding: .utf8)

        check(QuickViewerSupportedFile.isSupported(url: mdURL), ".md must be supported")
        check(QuickViewerSupportedFile.isSupported(url: markdownURL), ".markdown (case-insensitive) must be supported")
        check(QuickViewerSupportedFile.isSupported(url: canvasURL), ".canvas must be supported")
        check(QuickViewerSupportedFile.isSupported(url: sketchURL), ".textrasketch must be supported")
        check(!QuickViewerSupportedFile.isSupported(url: txtURL), ".txt must not be supported")
        check(!QuickViewerSupportedFile.isSupported(url: dirWithMdExt), "Directory with .md extension must be rejected")

        check(QuickViewerSupportedFile.fileKind(for: mdURL) == .markdown, "Expected .markdown kind")
        check(QuickViewerSupportedFile.fileKind(for: canvasURL) == .canvas, "Expected .canvas kind")
        check(QuickViewerSupportedFile.fileKind(for: sketchURL) == .sketch, "Expected .sketch kind")
        check(QuickViewerSupportedFile.displayTitle(for: markdownURL) == "Guide", "Expected stripped .markdown title")
        check(QuickViewerSupportedFile.displayTitle(for: sketchURL) == "Diagram", "Expected stripped .textrasketch title")

        // 2. Vault membership evaluation with directory boundary check
        let insideActiveURL = activeVaultURL.appendingPathComponent("Sub/Inside.md")
        let prefixCollisionURL = adjacentVaultURL.appendingPathComponent("Collision.md")
        let insideOtherURL = otherSavedVaultURL.appendingPathComponent("WorkNote.md")

        let savedVaults = [
            VaultDescriptor(name: "Active", rootPath: activeVaultURL.path),
            VaultDescriptor(name: "Work", rootPath: otherSavedVaultURL.path)
        ]

        check(
            QuickViewerVaultMembership.evaluate(fileURL: insideActiveURL, activeVaultURL: activeVaultURL, savedVaults: savedVaults)
                == .insideActiveVault(relativePath: "Sub/Inside.md"),
            "Expected file inside active vault"
        )
        check(
            QuickViewerVaultMembership.evaluate(fileURL: prefixCollisionURL, activeVaultURL: activeVaultURL, savedVaults: savedVaults)
                == .outsideVault,
            "Prefix /Vault2 must NOT match /Vault"
        )
        check(
            QuickViewerVaultMembership.evaluate(fileURL: insideOtherURL, activeVaultURL: activeVaultURL, savedVaults: savedVaults)
                == .insideOtherSavedVault(vault: savedVaults[1], relativePath: "WorkNote.md"),
            "Expected file inside other saved vault"
        )
        check(
            QuickViewerVaultMembership.evaluate(fileURL: mdURL, activeVaultURL: activeVaultURL, savedVaults: savedVaults)
                == .outsideVault,
            "Expected external file to be .outsideVault"
        )

        // 3. Subfolder collection & filename sanitization
        let mockNodes = [
            VaultNode(name: "Notes", url: activeVaultURL.appendingPathComponent("Notes"), relativePath: "Notes", kind: .folder, children: [
                VaultNode(name: "Archive", url: activeVaultURL.appendingPathComponent("Notes/Archive"), relativePath: "Notes/Archive", kind: .folder, children: []),
                VaultNode(name: "A.md", url: activeVaultURL.appendingPathComponent("Notes/A.md"), relativePath: "Notes/A.md", kind: .markdown)
            ]),
            VaultNode(name: "Inbox", url: activeVaultURL.appendingPathComponent("Inbox"), relativePath: "Inbox", kind: .folder, children: [])
        ]
        let subfolders = QuickViewerVaultImporter.collectSubfolders(from: mockNodes)
        check(subfolders == ["", "Inbox", "Notes", "Notes/Archive"], "Expected sorted subfolders starting with root '', got \(subfolders)")

        let sanitized = QuickViewerVaultImporter.sanitizedFilename("  Custom/Title:1  ", preservingExtensionOf: mdURL)
        check(sanitized == "Custom-Title-1.md", "Expected sanitized filename with preserved .md extension, got '\(sanitized)'")

        // 4. Copy & collision handling + Move
        do {
            let copy1 = try QuickViewerVaultImporter.transferFile(
                from: mdURL,
                toVaultRoot: activeVaultURL,
                subfolder: "Inbox/External",
                filename: "Draft",
                mode: .copy,
                fileManager: fm
            )
            check(copy1.relativePath == "Inbox/External/Draft.md", "Unexpected copy1 relativePath: \(copy1.relativePath)")
            check(fm.fileExists(atPath: mdURL.path), "Copy must keep source file")
            check(fm.fileExists(atPath: copy1.destinationURL.path), "Copy must create destination file")

            let copy2 = try QuickViewerVaultImporter.transferFile(
                from: mdURL,
                toVaultRoot: activeVaultURL,
                subfolder: "Inbox/External",
                filename: "Draft.md",
                mode: .copy,
                fileManager: fm
            )
            check(copy2.finalFilename == "Draft 2.md", "Collision must auto-suffix 'Draft 2.md', got \(copy2.finalFilename)")

            let moved = try QuickViewerVaultImporter.transferFile(
                from: canvasURL,
                toVaultRoot: activeVaultURL,
                subfolder: "",
                filename: "MovedBoard.canvas",
                mode: .move,
                fileManager: fm
            )
            check(moved.relativePath == "MovedBoard.canvas" && moved.wasMoved, "Move to root must report relativePath and wasMoved")
            check(!fm.fileExists(atPath: canvasURL.path), "Move must remove original source file")
            check(fm.fileExists(atPath: moved.destinationURL.path), "Move must place file at destination")
        } catch {
            check(false, "QuickViewerVaultImporter transferFile threw unexpectedly: \(error)")
        }
    }

    static func testCrossPlatformIOSSupport() {
        let fm = FileManager.default
        let tempBase = fm.temporaryDirectory.appendingPathComponent("TextraIOSCompatTest-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tempBase) }

        // 1. Canonical path normalization handles symlinked container prefixes (/var vs /private/var) consistently.
        let realVault = tempBase.appendingPathComponent("RealVault", isDirectory: true)
        let linkedVault = tempBase.appendingPathComponent("LinkedVault", isDirectory: true)
        try? fm.createDirectory(at: realVault, withIntermediateDirectories: true)
        try? fm.createSymbolicLink(at: linkedVault, withDestinationURL: realVault)

        let noteInReal = realVault.appendingPathComponent("MobileNote.md")
        try? "# Hello iOS".write(to: noteInReal, atomically: true, encoding: .utf8)
        let noteViaLink = linkedVault.appendingPathComponent("MobileNote.md")

        let membership = QuickViewerVaultMembership.evaluate(
            fileURL: noteViaLink,
            activeVaultURL: realVault,
            savedVaults: []
        )
        check(membership == .insideActiveVault(relativePath: "MobileNote.md"), "Symlink-canonicalized file path must match active vault membership, got \(membership)")

        // 2. External change evaluator deduplicates internal coordinator writes during iOS presenter callbacks.
        let evaluator = VaultExternalChangeEvaluator()
        let now = Date(timeIntervalSince1970: 1_750_000_000)
        evaluator.recordInternalWrite(relativePath: "Inbox/Voice.md", at: now)
        let batch = evaluator.filterExternalPaths(
            ["Inbox/Voice.md", "Inbox/EditedInFilesApp.md", ".textra/index.sqlite"],
            at: now.addingTimeInterval(0.3),
            graceInterval: 1.5
        )
        check(batch.changedRelativePaths == ["Inbox/EditedInFilesApp.md"], "Evaluator must preserve external edits while suppressing own recent writes and metadata files")

        // 3. Quick Viewer in-place import supports copying an external Files document into a vault folder.
        let externalNote = tempBase.appendingPathComponent("InboxNote.md")
        try? "Imported from Files".write(to: externalNote, atomically: true, encoding: .utf8)
        do {
            let copied = try QuickViewerVaultImporter.transferFile(
                from: externalNote,
                toVaultRoot: realVault,
                subfolder: "Inbox",
                filename: "InboxNote.md",
                mode: .copy,
                fileManager: fm
            )
            check(copied.relativePath == "Inbox/InboxNote.md" && !copied.wasMoved, "Copy import must preserve original and target Inbox subfolder")
            check(fm.fileExists(atPath: externalNote.path) && fm.fileExists(atPath: copied.destinationURL.path), "Copy import must leave both source and vault copy intact")
        } catch {
            check(false, "QuickViewerVaultImporter copy failed: \(error)")
        }

        // 4. Voice note formatting stays deterministic across macOS and iOS.
        let insertion = VoiceNoteMarkdownFormatter.formatMarkdownInsertion(
            mode: .audioAndTranscript,
            audioRelativePath: "Attachments/voice-ios.m4a",
            transcript: "Recorded on iPad",
            recordedAt: now
        )
        check(insertion.contains("![[Attachments/voice-ios.m4a]]") && insertion.contains("Recorded on iPad"), "VoiceNoteMarkdownFormatter must include audio embed and transcript")

        // 5. Vault creation syntax helper populates tutorial vault structure when requested.
        let localVaultURL = tempBase.appendingPathComponent("LocalIPadVault", isDirectory: true)
        do {
            try fm.createDirectory(at: localVaultURL, withIntermediateDirectories: true)
            let starterNote = localVaultURL.appendingPathComponent("Welcome.md")
            try "# Local Vault".write(to: starterNote, atomically: true, encoding: .utf8)
            check(fm.fileExists(atPath: starterNote.path), "Local vault root must be writable for On My iPhone/iPad vaults")
        } catch {
            check(false, "Local vault directory test failed: \(error)")
        }
    }

    static func testDetailsFormattingAnchorsAndClippedPathResolution() {
        // 1. <details> with inline Markdown + HTML tags, inline <summary> on opening line, and nested <details>.
        let detailsMD = """
        <details open><summary>**Outer** <em>Summary</em></summary>
        Body with **bold**, *italic*, <b>html-bold</b>, <em>html-em</em>, and <code>snippet</code>.

        <details>
        <summary>Nested Title</summary>
        Nested paragraph with ~~strike~~.
        </details>
        </details>
        """
        let doc = MarkdownParser.parse(detailsMD, syntax: .allEnabled)
        guard doc.blocks.count == 1,
              case .details(_, let summary, let isOpen, let innerBlocks, _) = doc.blocks[0] else {
            check(false, "Expected single outer .details block, got \(doc.blocks.count)")
            return
        }
        check(isOpen, "Expected outer <details open> to be initially open")
        check(summary == "**Outer** <em>Summary</em>", "Expected summary text with formatting preserved, got \(summary)")
        let summaryInlines = MarkdownParser.parseInlines(summary, syntax: .allEnabled)
        check(
            summaryInlines.contains(where: { if case .bold = $0 { return true }; return false })
                && summaryInlines.contains(where: { if case .italic = $0 { return true }; return false }),
            "Summary inline parsing must support both Markdown and HTML emphasis"
        )
        check(innerBlocks.count == 2, "Expected paragraph + nested details inside outer details, got \(innerBlocks.count)")
        if innerBlocks.count == 2, case .paragraph(_, let paraInlines, _) = innerBlocks[0] {
            let boldCount = paraInlines.filter { if case .bold = $0 { return true }; return false }.count
            let italicCount = paraInlines.filter { if case .italic = $0 { return true }; return false }.count
            let codeCount = paraInlines.filter { if case .inlineCode = $0 { return true }; return false }.count
            check(boldCount == 2 && italicCount == 2 && codeCount == 1, "Expected both Markdown and HTML bold/italic/code in <details> body (bold=\(boldCount), italic=\(italicCount), code=\(codeCount))")
        }

        // 2. Internal heading anchor links matching emoji & Cyrillic & duplicate headings.
        let anchorMD = """
        - [✨ Features](#-features)
        - [Особенности](#%D0%BE%D1%81%D0%BE%D0%B1%D0%B5%D0%BD%D0%BD%D0%BE%D1%81%D1%82%D0%B8)

        ## ✨ Features

        ### Sub Section

        ### Sub Section
        ## Особенности
        """
        let anchorDoc = MarkdownParser.parse(anchorMD, syntax: .allEnabled)
        check(MarkdownParser.findHeadingLine(matchingAnchor: "#-features", in: anchorDoc.headings) == 4, "Must resolve GitHub-style #-features anchor")
        check(MarkdownParser.findHeadingLine(matchingAnchor: "features", in: anchorDoc.headings) == 4, "Must also resolve normalized #features anchor")
        check(MarkdownParser.findHeadingLine(matchingAnchor: "%D0%BE%D1%81%D0%BE%D0%B1%D0%B5%D0%BD%D0%BD%D0%BE%D1%81%D1%82%D0%B8", in: anchorDoc.headings) == 9, "Must resolve percent-encoded Cyrillic anchor")
        check(MarkdownParser.findHeadingLine(matchingAnchor: "sub-section-1", in: anchorDoc.headings) == 8, "Must resolve duplicate heading anchor suffix -1")

        // 3. VaultManager.createNote into a subfolder under a symlinked vault root returns relativePath and reads cleanly.
        let fm = FileManager.default
        let tempBase = fm.temporaryDirectory.appendingPathComponent("textra-clipper-symlink-\(UUID().uuidString)", isDirectory: true)
        let realVault = tempBase.appendingPathComponent("RealVault", isDirectory: true)
        let linkVault = tempBase.appendingPathComponent("LinkedVault", isDirectory: true)
        defer { try? fm.removeItem(at: tempBase) }
        try? fm.createDirectory(at: realVault, withIntermediateDirectories: true)
        try? fm.createSymbolicLink(at: linkVault, withDestinationURL: realVault)

        let manager = VaultManager(cacheDirectoryOverride: tempBase.appendingPathComponent("Cache", isDirectory: true))
        do {
            try manager.openVault(at: linkVault, syntax: .allEnabled)
            let createdPath = try manager.createNote(
                named: "Clipped Page",
                inFolder: "/Clippings/",
                initialContent: "# Clipped",
                syntax: .allEnabled
            )
            check(createdPath == "Clippings/Clipped Page.md", "Clipped note path must preserve Clippings subfolder across symlinks, got \(createdPath)")
            let loaded = try manager.readNote(relativePath: createdPath)
            check(loaded.rawText == "# Clipped", "Newly clipped note must be immediately readable via returned relativePath")
        } catch {
            check(false, "VaultManager symlinked subfolder create/read failed: \(error)")
        }
    }

    static func testHTMLDocumentParserAndCSS() {
        // 1. Tag catalog completeness for every requested HTML5 & legacy category
        let sampleTags = [
            "html", "head", "body", "title", "base", "link", "meta", "style",
            "header", "nav", "main", "section", "article", "aside", "footer", "h1", "address", "search",
            "p", "hr", "pre", "blockquote", "ol", "ul", "menu", "li", "dl", "dt", "dd", "figure", "figcaption", "div",
            "a", "em", "strong", "small", "s", "cite", "q", "dfn", "abbr", "ruby", "rt", "rp", "data", "time",
            "code", "var", "samp", "kbd", "sub", "sup", "i", "b", "u", "mark", "bdi", "bdo", "span", "br", "wbr", "ins", "del",
            "table", "caption", "colgroup", "col", "tbody", "thead", "tfoot", "tr", "td", "th",
            "form", "label", "input", "button", "select", "datalist", "optgroup", "option", "textarea", "output", "fieldset", "legend", "progress", "meter",
            "details", "summary", "dialog",
            "picture", "source", "img", "iframe", "embed", "object", "video", "audio", "track", "map", "area", "canvas", "math", "svg", "template", "slot",
            "script", "noscript",
            "center", "font", "marquee", "acronym", "big", "strike", "tt", "frameset", "frame", "noframes",
            "applet", "param", "dir", "plaintext", "xmp", "basefont", "isindex", "listing", "nextid", "spacer", "nobr", "multicol", "blink"
        ]
        for t in sampleTags {
            check(HTMLTagCatalog.isKnownHTMLTag(t), "HTMLTagCatalog must recognize tag <\(t)>")
        }

        // 2. Nested DOM parsing, implicit closing, raw text tags, entities, and CSS cascade
        let html = """
        <style>
        .alert { color: crimson; font-weight: bold; }
        #box { background-color: #112233; padding: 12px; }
        </style>
        <div id="box" class="alert" style="text-align: center;">
          <span>Tom &amp; Jerry &#x2192; 10&nbsp;m</span>
          <script>const x = 1 < 2;</script>
          <ul><li>One<li>Two</ul>
        </div>
        """
        let sheet = HTMLStyleSheet.parse(fromHTML: html)
        let nodes = HTMLDocumentParser.parseFragment(html)
        let divNode = nodes.compactMap { node -> HTMLTagNode? in
            if case .element(let el) = node, el.tag == "div" { return el }
            return nil
        }.first
        check(divNode != nil, "Expected top-level <div> element")
        if let divNode {
            let resolved = sheet.resolvedStyle(for: divNode)
            check(resolved.textColor == "crimson", "Expected class CSS color cascade, got \(resolved.textColor ?? "nil")")
            check(resolved.backgroundColor == "#112233", "Expected #id CSS background cascade")
            check(resolved.textAlign == .center, "Expected inline style text-align: center override")
            check(resolved.isBold == true, "Expected bold from .alert rule")
            check(divNode.plainText.contains("Tom & Jerry → 10\u{00A0}m"), "Expected decoded HTML entities, got \(divNode.plainText)")
            check(!divNode.plainText.contains("const x"), "<script> inner content must stay hidden from plainText")
            let lis = divNode.descendants(named: "li")
            check(lis.count == 2 && lis[0].plainText == "One" && lis[1].plainText == "Two", "Implicitly closed <li> elements must parse cleanly")
        }

        // 3. Invisible detection & export sanitization
        check(HTMLDocumentParser.isCompletelyInvisible("<!-- secret comment --><style>.a{}</style><meta charset=\"utf-8\">"), "Comments, <style>, and <meta> must report completely invisible")
        check(!HTMLDocumentParser.isCompletelyInvisible("<p>Visible</p>"), "Paragraph HTML must not report invisible")
        let dirty = #"<div onclick="alert(1)"><script>evil()</script><a href="javascript:steal()">Bad</a></div>"#
        let cleaned = HTMLDocumentParser.sanitizeForExport(dirty)
        check(!cleaned.lowercased().contains("<script") && !cleaned.lowercased().contains("onclick") && !cleaned.lowercased().contains("javascript:"), "Sanitizer must strip script, on* handlers, and javascript: URLs")

        // 4. Inline flow whitespace normalization & nested Markdown inside HTML tags
        let centerHTML = """
        <center>
          <font color="red" size="4"><b>Тема закрыта за флуд.</b></font>
          <br>
          <small>Причина: 47 сообщений «спасибо, соберу!» без схемы.</small>
        </center>
        """
        let centerNodes = HTMLDocumentParser.parseFragment(centerHTML)
        if case .element(let centerEl) = centerNodes.first {
            let flow = HTMLDocumentParser.serializeInlineFlow(centerEl.children)
            check(
                flow == #"<font color="red" size="4"><b>Тема закрыта за флуд.</b></font><br><small>Причина: 47 сообщений «спасибо, соберу!» без схемы.</small>"#,
                "serializeInlineFlow must collapse indentation newlines around <br> (got: \(flow))"
            )
        } else {
            check(false, "Expected <center> root element")
        }

        let spacedInline = HTMLDocumentParser.parseFragment("<b>A</b> <i>B</i> <code>a   b</code>")
        let serializedSpaced = HTMLDocumentParser.serializeInlineFlow(spacedInline)
        check(
            serializedSpaced == "<b>A</b> <i>B</i> <code>a   b</code>",
            "serializeInlineFlow must preserve spaces between inline tags and inside <code> (got: \(serializedSpaced))"
        )

        let marqueeNodes = HTMLDocumentParser.parseFragment("<marquee>Hello **bold** *italic* `code`</marquee>")
        if case .element(let marqueeEl) = marqueeNodes.first {
            let marqueeInlines = MarkdownParser.parseInlines(
                HTMLDocumentParser.serializeInlineFlow(marqueeEl.children),
                lineNumber: 1,
                syntax: .allEnabled
            )
            let hasBold = marqueeInlines.contains {
                if case .bold = $0 { return true }
                return false
            }
            let hasItalic = marqueeInlines.contains {
                if case .italic = $0 { return true }
                return false
            }
            let hasCode = marqueeInlines.contains {
                if case .inlineCode = $0 { return true }
                return false
            }
            check(hasBold && hasItalic && hasCode, "Markdown inside <marquee> must parse bold, italic, and inline code")
        } else {
            check(false, "Expected <marquee> root element")
        }

        let nobrInlines = MarkdownParser.parseInlines("<nobr><b>Very important</b> long-line value</nobr>", lineNumber: 1, syntax: .allEnabled)
        let nobrHasNestedBold: Bool = nobrInlines.contains { inline in
            if case .styledHTML(let tag, _, let children) = inline, tag == "nobr" {
                return children.contains {
                    if case .bold = $0 { return true }
                    return false
                }
            }
            return false
        }
        check(nobrHasNestedBold, "<nobr> must preserve nested bold inline node")

        // 5. <details> and balanced HTML blocks ignoring inline backticks and fenced code blocks
        let detailsWithInlineTag = """
        <details open>
        <summary>Open by default: Architecture Notes</summary>

        Inside `<details>` you can place **Markdown** paragraphs, checklists, and links.

        - [x] Pure Swift parser & serializer
        - [ ] Test light and dark themes

        </details>
        """
        let parsedDetailsDoc = MarkdownParser.parse(detailsWithInlineTag, syntax: .allEnabled)
        if case .details(_, let summary, let isOpen, let innerBlocks, _)? = parsedDetailsDoc.blocks.first {
            check(
                summary == "Open by default: Architecture Notes" && isOpen,
                "<details open> with inline `<details>` must parse summary and open state cleanly"
            )
            let hasParagraph = innerBlocks.contains {
                if case .paragraph = $0 { return true }
                return false
            }
            let hasTask = innerBlocks.contains {
                if case .taskList(_, let items, _, _) = $0 {
                    return !items.isEmpty
                }
                return false
            }
            check(hasParagraph && hasTask, "<details> body must parse inner paragraph and checklist")
        } else {
            check(false, "Expected <details> block to parse instead of raw text (got: \(parsedDetailsDoc.blocks))")
        }

        let detailsWithFence = """
        <details>
        <summary>Code Example</summary>

        ```html
        <details>
          <summary>Nested in fence</summary>
        ```

        </details>
        """
        let fencedDetailsDoc = MarkdownParser.parse(detailsWithFence, syntax: .allEnabled)
        if case .details(_, let summary, let isOpen, _, _)? = fencedDetailsDoc.blocks.first {
            check(summary == "Code Example" && !isOpen, "<details> with fenced unclosed <details> inside must still close cleanly")
        } else {
            check(false, "Expected fenced <details> block to close cleanly")
        }

        let divWithInlineTag = """
        <div>
        Use `<div>` in examples.
        </div>
        """
        let divDoc = MarkdownParser.parse(divWithInlineTag, syntax: .allEnabled)
        if case .htmlBlock(_, let raw, _)? = divDoc.blocks.first {
            check(raw.contains("</div>") && raw.contains("`<div>`"), "<div> with inline `<div>` must close cleanly on </div>")
        } else {
            check(false, "Expected <div> HTML block to parse cleanly")
        }
    }

    static func testExtendedHTMLMarkdownParsingAndRoundTrip() {
        let md = """
        <style>.tag-pill { color: teal; }</style>

        <!-- hidden comment -->

        Inline <a href="https://example.com" title="Ex">link</a>, <span style="color: orange">amber</span>, <abbr title="HyperText">HTML</abbr>, <ruby>漢<rp>(</rp><rt>かん</rt><rp>)</rp></ruby>, <font color="blue">legacy</font><wbr>.

        <div class="card">
          <p>Inside div with <b style="color: red;">styled bold</b></p>
        </div>

        <table>
          <caption>Quarterly</caption>
          <tr><th colspan="2">Summary</th></tr>
          <tr><td>Q1</td><td>42</td></tr>
        </table>

        <form>
          <input type="checkbox" checked>
          <progress value="75" max="100"></progress>
          <meter value="0.8" min="0" max="1" low="0.3" high="0.7" optimum="0.9"></meter>
        </form>

        <dialog open>Hello modal</dialog>

        <svg width="100" height="40"><rect x="0" y="0" width="80" height="30" fill="teal" /></svg>
        """
        let doc = MarkdownParser.parse(md, syntax: .allEnabled)
        let htmlBlocks = doc.blocks.compactMap { block -> String? in
            if case .htmlBlock(_, let raw, _) = block { return raw }
            return nil
        }
        check(htmlBlocks.count >= 6, "Expected HTML blocks for style, comment, div, table, form, dialog, svg (got \(htmlBlocks.count))")
        check(htmlBlocks.contains(where: { $0.contains("colspan=\"2\"") }), "Table block must preserve raw colspan HTML")

        let hasStyledSpan = doc.blocks.contains { block in
            if case .paragraph(_, let inlines, _) = block {
                return inlines.contains {
                    if case .styledHTML(let tag, _, _) = $0 { return tag == "span" }
                    return false
                }
            }
            return false
        }
        check(hasStyledSpan, "Inline <span style=...> must parse into .styledHTML")

        // 100% Lossless AST round-trip
        let roundTripped = MarkdownSerializer.serialize(doc)
        let reparsed = MarkdownParser.parse(roundTripped, syntax: .allEnabled)
        check(reparsed.blocks.count == doc.blocks.count, "Lossless round-trip must preserve exact HTML & Markdown block count")

        // Category gating check
        var noForms = SyntaxExtensionSettings.allEnabled
        noForms.htmlFormsAndControls = false
        let docNoForms = MarkdownParser.parse("<form><progress value=\"50\" max=\"100\"></progress></form>", syntax: noForms)
        let parsedAsHTMLBlockWhenDisabled = docNoForms.blocks.contains {
            if case .htmlBlock = $0 { return true }
            return false
        }
        check(!parsedAsHTMLBlockWhenDisabled, "Disabling htmlFormsAndControls must leave <form> as plain text")

        // Sanitized HTML Export
        let exported = NoteHTMLExporter.exportHTML(
            title: "HTML Test",
            rawMarkdown: "<script>alert(1)</script>\n\n<div class=\"ok\">Hello</div>",
            relativePath: "Test.md",
            syntaxSettings: .allEnabled
        )
        check(!exported.lowercased().contains("alert(1)") && exported.contains("Hello"), "HTML export must sanitize <script> while preserving safe HTML blocks")

        // HTML <code> decodes entities, backtick inline code keeps raw entities verbatim
        let codeMix = MarkdownParser.parseInlines("<code>&lt;div&gt;</code> vs `<b>literal</b>`", syntax: .allEnabled)
        let codeValues = codeMix.compactMap { inline -> String? in
            if case .inlineCode(let c) = inline { return c }
            return nil
        }
        check(codeValues == ["<div>", "<b>literal</b>"], "HTML <code> should decode entities while backtick code stays verbatim, got \(codeValues)")

        // Custom heading {#anchor} extraction & jump resolution + lossless display stripping
        let customAnchorDoc = MarkdownParser.parse("## 3. Inline Semantics {#sec-inline}\n\n## Render &lt;svg&gt;\n\nBody", syntax: .allEnabled)
        check(customAnchorDoc.headings.first?.title == "3. Inline Semantics", "Heading title must strip {#sec-inline}")
        check(customAnchorDoc.headings.first?.anchor == "sec-inline", "Heading anchor must extract 'sec-inline'")
        check(MarkdownParser.findHeadingLine(matchingAnchor: "#sec-inline", in: customAnchorDoc.headings) == 1, "Anchor lookup must match #sec-inline")
        check(customAnchorDoc.headings.count == 2 && customAnchorDoc.headings[1].title == "Render <svg>", "Heading title must decode HTML entities")
        check(MarkdownParser.findHeadingLine(matchingAnchor: "#render-svg", in: customAnchorDoc.headings) == 3, "Heading anchor must match decoded entities without 'lt'/'gt'")
        if case .heading(_, _, let hInlines, _) = customAnchorDoc.blocks.first {
            let strippedPlain = MarkdownInline.plainText(from: MarkdownParser.strippingHeadingCustomAnchor(from: hInlines))
            check(strippedPlain == "3. Inline Semantics", "Display heading helper must strip {#sec-inline}, got '\(strippedPlain)'")
        }
    }

    static func testHTMLMarkdownConverterBidirectional() {
        // 1. HTML -> Markdown (Safe Mode preserves attributed tags & complex tables, converts plain tags & preserves unique HTML)
        let htmlSample = """
        ---
        title: Conversion
        ---
        <h1>Title</h1>

        Paragraph with <strong>bold</strong>, <em>italic</em>, <del>strike</del>, <b style="color:red;">styled bold</b>, <u>underline</u>, <kbd>⌘P</kbd>, <mark>hi</mark>, and <sup>2</sup>.

        <a href="https://apple.com">Apple</a> and <a href="https://apple.com" target="_blank">NewTab</a> and [[WikiNote]] and `<code>raw</code>` and $x^2$.

        <pre><code class="language-swift">let a = 1</code></pre>

        <table>
          <thead><tr><th>Name</th><th align="right">Val</th></tr></thead>
          <tbody><tr><td>A</td><td align="right">10</td></tr></tbody>
        </table>

        <table border="1">
          <tr><td colspan="2">Span</td></tr>
        </table>
        """
        let safeToMD = HTMLMarkdownConverterEngine.convert(
            htmlSample,
            direction: .htmlToMarkdown,
            settings: HTMLConverterSettings(preserveNonEquivalents: true)
        )
        check(safeToMD.convertedText.contains("title: Conversion"), "YAML frontmatter must remain untouched")
        check(safeToMD.convertedText.contains("# Title"), "<h1> must convert to # Heading")
        check(safeToMD.convertedText.contains("**bold**") && safeToMD.convertedText.contains("*italic*") && safeToMD.convertedText.contains("~~strike~~"), "Plain <strong>/<em>/<del> must convert to Markdown")
        check(safeToMD.convertedText.contains("<b style=\"color:red;\">styled bold</b>"), "Safe Mode must preserve <b> with style attribute")
        check(safeToMD.convertedText.contains("<u>underline</u>") && safeToMD.convertedText.contains("<kbd>⌘P</kbd>"), "Unique HTML tags (<u>, <kbd>) must remain untouched")
        check(safeToMD.convertedText.contains("==hi==") && safeToMD.convertedText.contains("^2^"), "Textra syntax pairs (<mark>, <sup>) must convert when enabled")
        check(safeToMD.convertedText.contains("[Apple](https://apple.com)") && safeToMD.convertedText.contains("<a href=\"https://apple.com\" target=\"_blank\">NewTab</a>"), "Links without extra attrs convert, links with target=\"_blank\" are preserved in Safe Mode")
        check(safeToMD.convertedText.contains("[[WikiNote]]") && safeToMD.convertedText.contains("`<code>raw</code>`") && safeToMD.convertedText.contains("$x^2$"), "Protected wikilinks, inline code, and math must stay untouched")
        check(safeToMD.convertedText.contains("```swift\nlet a = 1\n```"), "<pre><code class=\"language-swift\"> must convert to fenced code block")
        check(safeToMD.convertedText.contains("| Name | Val |") && safeToMD.convertedText.contains("<table border=\"1\">"), "Simple table converts to GFM while colspan/bordered table stays HTML in Safe Mode")
        check(safeToMD.skippedDueToAttributesCount >= 3, "Expected Safe Mode skip counter >= 3")

        // Force mode (Safe Mode OFF) strips unmapped attributes and converts
        let forceToMD = HTMLMarkdownConverterEngine.convert(
            "<b style=\"color:red;\">styled</b>",
            direction: .htmlToMarkdown,
            settings: HTMLConverterSettings(preserveNonEquivalents: false)
        )
        check(forceToMD.convertedText == "**styled**", "With Safe Mode off, attributed <b> must convert to **styled**")

        // 2. Markdown -> HTML
        let mdSample = """
        # Section Title

        Text with **strong**, *emph*, ~~gone~~, ==marked==, ^sup^, ~sub~, [Web](https://example.org), and `inline`. ^blk12

        - Alpha
        - Beta

        > Plain quote

        > [!NOTE] Keep Callout
        > Body

        ```python
        print("<ok>")
        ```
        """
        let toHTML = HTMLMarkdownConverterEngine.convert(
            mdSample,
            direction: .markdownToHTML,
            settings: HTMLConverterSettings()
        )
        check(toHTML.convertedText.contains("<h1>Section Title</h1>"), "ATX heading must convert to <h1>")
        check(toHTML.convertedText.contains("<strong>strong</strong>") && toHTML.convertedText.contains("<em>emph</em>") && toHTML.convertedText.contains("<del>gone</del>"), "Emphasis must convert to HTML5 tags")
        check(toHTML.convertedText.contains("<mark>marked</mark>") && toHTML.convertedText.contains("<sup>sup</sup>") && toHTML.convertedText.contains("<sub>sub</sub>"), "Textra extensions must convert to <mark>/<sup>/<sub>")
        check(toHTML.convertedText.contains("<a href=\"https://example.org\">Web</a>") && toHTML.convertedText.contains("<code>inline</code>"), "Links and inline code must convert to HTML")
        check(toHTML.convertedText.contains("^blk12"), "Trailing ^block-id must remain preserved")
        check(toHTML.convertedText.contains("<ul>\n  <li>Alpha</li>\n  <li>Beta</li>\n</ul>"), "Bullet list must convert to <ul>/<li>")
        check(toHTML.convertedText.contains("<blockquote>") && toHTML.convertedText.contains("> [!NOTE] Keep Callout"), "Plain blockquote converts while Obsidian callout stays untouched")
        check(toHTML.convertedText.contains("<pre><code class=\"language-python\">print(\"&lt;ok&gt;\")</code></pre>"), "Fenced code block must convert and escape HTML entities")
    }

    static func testHTMLCrossPluginIntegration() {
        // 1. Markdown Linter protects raw HTML & formats multi-line HTML indentation
        let linterInput = """
        <style>
        .box::before { content: "* keep"; }
        </style>

        <div>
        <p>Hello</p>
        <ul>
        <li>Item 1</li>
        </ul>
        </div>
        """
        let lintResult = MarkdownLinterEngine.lint(linterInput, settings: LinterSettings())
        check(lintResult.formattedText.contains("* keep"), "Linter must protect <style> raw HTML content verbatim")
        check(lintResult.formattedText.contains("<div>\n  <p>Hello</p>\n  <ul>\n    <li>Item 1</li>\n  </ul>\n</div>"), "Linter must cleanly indent multi-line HTML blocks, got:\n\(lintResult.formattedText)")

        // 2. Web Clipper Rich HTML mode preserves complex tables, <video>, <svg>, <dl>, <u>, <abbr>
        let richPage = """
        <html><body><article>
        <h1>Rich Clip</h1>
        <p>Text with <u>underline</u> and <abbr title="HyperText">HTML</abbr>.</p>
        <table><caption>Merged</caption><tr><th colspan="2">Span</th></tr><tr><td>A</td><td>B</td></tr></table>
        <video src="/media/demo.mp4" poster="/media/thumb.jpg"></video>
        <svg width="80" height="40"><rect width="80" height="40"/></svg>
        <dl><dt>Term</dt><dd>Definition</dd></dl>
        </article></body></html>
        """
        let clipped = WebClipperEngine.convert(
            html: richPage,
            sourceURL: URL(string: "https://example.org/docs/page"),
            mode: .richHTML,
            includeFrontmatter: false
        )
        check(clipped.markdown.contains("<u>underline</u>") && clipped.markdown.contains("<abbr title=\"HyperText\">HTML</abbr>"), "Rich HTML Web Clipper must preserve semantic inline tags")
        check(clipped.markdown.contains("colspan=\"2\"") && clipped.markdown.contains("<caption>Merged</caption>"), "Rich HTML Web Clipper must preserve merged HTML tables")
        check(clipped.markdown.contains("<video controls src=\"https://example.org/media/demo.mp4\""), "Rich HTML Web Clipper must preserve <video> and resolve relative URLs")
        check(clipped.markdown.contains("<svg") && clipped.markdown.contains("<dl>"), "Rich HTML Web Clipper must preserve <svg> and <dl>")

        // 3. Outliner & Advanced Tables HTML read + round-trip
        let htmlDoc = """
        <ul>
          <li>First item
            <ul>
              <li><input type="checkbox" checked> Nested task</li>
            </ul>
          </li>
        </ul>

        <table>
          <thead>
            <tr>
              <th>Item</th>
              <th style="text-align: right">Price</th>
            </tr>
          </thead>
          <tbody>
            <tr>
              <td>Book</td>
              <td style="text-align: right">120</td>
            </tr>
          </tbody>
        </table>
        """
        let extractedLists = OutlinerEngine.extractLists(from: htmlDoc)
        check(extractedLists.count == 1 && extractedLists[0].outputFormat == .html && extractedLists[0].items.count == 2, "Outliner must parse HTML <ul>/<ol> lists")
        check(extractedLists[0].items[1].isTask && extractedLists[0].items[1].isCompleted && extractedLists[0].items[1].indentLevel == 1, "Outliner must parse nested HTML checkbox task and indentLevel")
        let serializedListHTML = OutlinerEngine.serializeHTML(extractedLists[0].items, ordered: false)
        check(serializedListHTML.contains("<ul>") && serializedListHTML.contains("<input type=\"checkbox\" checked>"), "Outliner HTML serializer must emit nested checkbox <li>")

        let extractedTables = AdvancedTablesEngine.extractAllTables(from: htmlDoc)
        check(extractedTables.count == 1 && extractedTables[0].outputFormat == .html && extractedTables[0].headers == ["Item", "Price"], "AdvancedTablesEngine must parse flat HTML <table>")
        check(extractedTables[0].alignments == [.none, .right], "AdvancedTablesEngine must preserve HTML table column alignments")
        let serializedTableHTML = AdvancedTablesEngine.serialize(extractedTables[0])
        check(serializedTableHTML.contains("<table>") && serializedTableHTML.contains("<td style=\"text-align: right\">120</td>"), "AdvancedTablesEngine must serialize HTML tables cleanly")

        let mergedHTMLTable = "<table><tr><th colspan=\"2\">Merged</th></tr></table>"
        check(AdvancedTablesEngine.extractAllTables(from: mergedHTMLTable).isEmpty, "Merged colspan/rowspan tables must not be flattened by AdvancedTablesEngine")

        // 4. Tasks Manager + Dataview HTML support
        let tasksHTMLNote = """
        <style>
        a::before { content: ""; }
        </style>
        <p>status:: active</p>
        <li><input type="checkbox"> Review HTML specs ⏫ 📅 2026-12-20 🔁 every 1 week</li>
        """
        let extractedTasks = TasksEngine.extractTasks(fromRawText: tasksHTMLNote, relativePath: "Specs.md", noteTitle: "Specs")
        check(extractedTasks.count == 1 && !extractedTasks[0].isCompleted && extractedTasks[0].priority == .high && extractedTasks[0].cleanText == "Review HTML specs", "TasksEngine must parse HTML checkbox tasks with metadata")
        let toggledHTML = TasksEngine.toggleTask(extractedTasks[0], in: tasksHTMLNote)
        check(toggledHTML.contains("<input type=\"checkbox\" checked>") && toggledHTML.contains("📅 2026-12-27"), "Toggling recurring HTML checkbox task must check it and spawn next occurrence")

        let dvFields = DataviewEngine.extractInlineFields(from: tasksHTMLNote)
        check(dvFields["status"] == "active" && dvFields["a"] == nil, "Dataview must extract HTML-wrapped inline fields while ignoring CSS pseudo-elements")

        // 5. MarkdownParser HTML metadata, MCP headings, Spotlight, Semantic RAG, Flashcards
        let metadataHTML = """
        <section>
          <h2 id="sec-custom">HTML &amp; Core</h2>
          <p>Link to <a href="TargetNote#Part1">Target</a> and [[WikiInHTML]] #html-tag</p>
        </section>
        """
        let parsedDoc = MarkdownParser.parse(metadataHTML)
        check(parsedDoc.headings.contains(where: { $0.level == 2 && $0.title == "HTML & Core" && $0.anchor == "sec-custom" }), "MarkdownParser must index <h1>-<h6> inside HTML blocks")
        check(parsedDoc.wikilinks.contains(where: { $0.target == "TargetNote" && $0.heading == "Part1" }) && parsedDoc.wikilinks.contains(where: { $0.target == "WikiInHTML" }), "MarkdownParser must index internal <a href> and [[wikilinks]] inside HTML blocks")
        check(parsedDoc.tags.contains("html-tag"), "MarkdownParser must index #tags inside HTML blocks")

        let mcpOutline = MCPNoteReaderEngine.extractOutline(from: metadataHTML)
        check(mcpOutline.headings.contains(where: { $0.level == 2 && $0.title == "HTML & Core" }), "MCPNoteReaderEngine must include <h1>-<h6> in outline")

        let noisyHTML = "<style>.a { color: red; }</style><svg><path d=\"M0 0\"/></svg><p>Clean &amp; searchable</p>"
        let spotlightText = SpotlightDescriptorBuilder.plainTextForSpotlight(from: noisyHTML)
        check(spotlightText == "Clean & searchable", "Spotlight plainTextForSpotlight must strip <style>/<svg>/tags and decode entities, got '\(spotlightText)'")

        let cardsHTML = "<style>.x::after { content: ''; }</style>\n#flashcards\n<p>Capital of France :: Paris</p>\n<li>Water ::: H2O</li>"
        let cards = SpacedRepetitionEngine.extractCardsFromMarkdown(cardsHTML, sourcePath: "Deck.md", sourceTitle: "Deck")
        check(cards.count == 3 && cards.contains(where: { $0.question == "Capital of France" && $0.answer == "Paris" }), "SpacedRepetitionEngine must strip HTML tags from flashcards and skip <style>")
    }

    static func testMermaidFlowchartLineBreaksAndGanttLabels() {
        let flowchartSource = """
        flowchart TD
            B --> C{"Окно запуска<br>открыто?"}
            C -->|Да| D["Гомановский перелёт<br/>~7 месяцев"]
            C -->|Нет| E["Ожидание<br />26 месяцев"]
            E -->|Ещё разок| B
        """
        if case .flowchart(let dir, let nodes, let edges) = MermaidParser.parse(flowchartSource) {
            check(dir == .topDown, "Expected TD flowchart direction")
            let nodeC = nodes.first(where: { $0.id == "C" })
            let nodeD = nodes.first(where: { $0.id == "D" })
            let nodeE = nodes.first(where: { $0.id == "E" })
            check(nodeC?.label == "Окно запуска\nоткрыто?" && nodeC?.shape == .diamond, "Mermaid <br> in diamond node should become newline, got \(nodeC?.label ?? "nil")")
            check(nodeD?.label == "Гомановский перелёт\n~7 месяцев", "Mermaid <br/> in rectangle node should become newline")
            check(nodeE?.label == "Ожидание\n26 месяцев", "Mermaid <br /> in rectangle node should become newline")
            check(edges.contains(where: { $0.from == "E" && $0.to == "B" && $0.label == "Ещё разок" }), "Back-edge Cyrillic label mismatch")
        } else {
            check(false, "Expected parsed flowchart diagram")
        }

        let ganttSource = """
        gantt
            title План недели
            section Готово
            Черновик витрины : done, 2d
            section В работе
            Редактура и полировка : active, 3d
            section Впереди
            Публикация демо : 2d
        """
        if case .gantt(let title, let sections) = MermaidParser.parse(ganttSource) {
            check(title == "План недели", "Gantt title mismatch")
            let allTasks = sections.flatMap(\.tasks)
            check(allTasks.count == 3, "Expected 3 Gantt tasks")
            if allTasks.count == 3 {
                check(allTasks[0].durationLabel == "2d" && allTasks[0].startIndex == 0 && allTasks[0].durationUnits == 2, "Gantt task 0 duration/start mismatch")
                check(allTasks[1].durationLabel == "3d" && allTasks[1].startIndex == 2 && allTasks[1].durationUnits == 3, "Gantt task 1 should start sequentially at 2")
                check(allTasks[2].durationLabel == "2d" && allTasks[2].startIndex == 5 && allTasks[2].durationUnits == 2, "Gantt task 2 should start sequentially at 5")
                check(Set(allTasks.map(\.id)).count == 3, "Gantt tasks must have unique IDs")
            }
        } else {
            check(false, "Expected parsed Gantt diagram")
        }
    }

    static func testTableFormulaArithmeticAndDependencies() {
        let budgetMD = """
        | Статья | Цена, ₽ | Дней | Итого |
        | :--- | ---: | ---: | ---: |
        | Жильё | 4500 | 5 | =B1*C1 |
        | Еда | 2200 ₽ | 5 | =B2*C2 |
        | Транспорт | 900 | 3 | =B3*C3 |
        | **Среднее / сумма** | =AVG(B1:B3) | =SUM(C1:C3) | =SUM(D1:D3) |
        """
        guard let table = AdvancedTablesEngine.extractFirstTable(from: budgetMD) else {
            check(false, "Failed to extract budget table")
            return
        }
        check(AdvancedTablesEngine.evaluateCell("=B1*C1", rowIndex: 0, colIndex: 3, rows: table.rows) == "22500", "D1 =B1*C1 mismatch")
        check(AdvancedTablesEngine.evaluateCell("=B2*C2", rowIndex: 1, colIndex: 3, rows: table.rows) == "11000", "D2 =B2*C2 with currency symbol mismatch")
        check(AdvancedTablesEngine.evaluateCell("=B3*C3", rowIndex: 2, colIndex: 3, rows: table.rows) == "2700", "D3 =B3*C3 mismatch")
        check(AdvancedTablesEngine.evaluateCell("=AVG(B1:B3)", rowIndex: 3, colIndex: 1, rows: table.rows) == "2533.33", "AVG(B1:B3) mismatch")
        check(AdvancedTablesEngine.evaluateCell("=SUM(C1:C3)", rowIndex: 3, colIndex: 2, rows: table.rows) == "13", "SUM(C1:C3) mismatch")
        check(AdvancedTablesEngine.evaluateCell("=SUM(D1:D3)", rowIndex: 3, colIndex: 3, rows: table.rows) == "36200", "Chained SUM(D1:D3) mismatch")

        // Precedence, parentheses, unary minus, ROUND, division-by-zero, and cycle protection
        check(AdvancedTablesEngine.evaluateCell("=2+3*4", rowIndex: 0, colIndex: 0, rows: table.rows) == "14", "Operator precedence mismatch")
        check(AdvancedTablesEngine.evaluateCell("=(2+3)*4", rowIndex: 0, colIndex: 0, rows: table.rows) == "20", "Parentheses precedence mismatch")
        check(AdvancedTablesEngine.evaluateCell("=(100-20)/4", rowIndex: 0, colIndex: 0, rows: table.rows) == "20", "Division expression mismatch")
        check(AdvancedTablesEngine.evaluateCell("=-10+25", rowIndex: 0, colIndex: 0, rows: table.rows) == "15", "Unary minus mismatch")
        check(AdvancedTablesEngine.evaluateCell("=ROUND(AVG(B1:B3), 1)", rowIndex: 3, colIndex: 1, rows: table.rows) == "2533.3", "Nested ROUND(AVG(...)) mismatch")
        check(AdvancedTablesEngine.evaluateCell("=10/0", rowIndex: 0, colIndex: 0, rows: table.rows) == "=10/0", "Division by zero must fall back to raw formula")

        let cycleRows = [["=B1", "=A1"]]
        check(AdvancedTablesEngine.evaluateCell("=B1", rowIndex: 0, colIndex: 0, rows: cycleRows) == "=B1", "Cyclic formula must safely fall back to raw formula")
    }

    static func testStartupCrashAndPerfGuards() {
        // 1. SQLiteFTSIndex vector decoding across odd and standard sizes
        let fts = SQLiteFTSIndex(databaseURL: nil)
        for dim in [1, 3, 7, 15, 384] {
            let path = "note_\(dim).md"
            let vec = (0..<dim).map { Float($0) * 0.25 + 0.1 }
            let emb = StoredNoteEmbedding(
                relativePath: path,
                contentHash: "hash-\(dim)",
                languageCode: "en",
                modelID: "test-model",
                dimension: dim,
                vector: vec,
                keywords: ["swift": 1.0]
            )
            fts.upsertEmbedding(emb)
            let fetched = fts.fetchEmbedding(relativePath: path)
            check(fetched?.vector == vec, "Embedding vector round-trip failed for dim \(dim)")
        }
        let allFetched = fts.fetchAllEmbeddings()
        check(allFetched.count == 5, "Expected 5 persisted embeddings")

        // 2. Cyrillic HTML block parsing (previously risked String.Index mismatch in htmlTagNetDelta)
        let cyrillicHTML = "<div>Привет Мир</div>\n<div><span>Вторая строка</span></div>"
        let htmlDoc = MarkdownParser.parse(cyrillicHTML)
        check(htmlDoc.blocks.count >= 1, "Cyrillic HTML block must parse cleanly without index trap")

        // 3. Long paragraph performance with <kbd> and nested <span>
        let chunk = "Обычный текст перед тегом <span class=\"note\">важно</span> и <kbd>⌘P</kbd> для палитры. "
        let hugeParagraph = String(repeating: chunk, count: 160)
        let start = Date()
        let hugeDoc = MarkdownParser.parse(hugeParagraph)
        let elapsed = Date().timeIntervalSince(start)
        check(!hugeDoc.blocks.isEmpty && elapsed < 2.0, "Long paragraph with <kbd>/<span> should parse quickly, took \(elapsed)s")
    }

    static func testFlashcardsRichParsingAndMermaidBranching() {
        let flashcardsNote = """
        ## Карточки для запоминания

        Что такое парсек? :: Расстояние, с которого радиус орбиты Земли виден под углом 1″ — примерно 3,26 светового года.

        Световой год ::: Расстояние, которое свет проходит за год — 9,46 трлн км

        Какова скорость света в вакууме? :: Ровно **299 792 458 м/с** — метр определён через неё.

        Сколько длится солнечный цикл активности? :: Около **11 лет** — от смены полярности магнитного поля Солнца до следующей.

        Что такое тёмная материя? :: Невидимая масса, которая держит галактики вместе — ==purple:27% Вселенной==.
        """
        let cards = SpacedRepetitionEngine.extractCardsFromMarkdown(
            flashcardsNote,
            sourcePath: "Astronomy/Cards.md",
            sourceTitle: "Cards"
        )
        // 4 single-direction `::` cards + 2 generated from 1 bidirectional `:::` card = 6 items.
        check(cards.count == 6, "Expected 6 cards (4 single + 2 bidirectional), got \(cards.count)")

        if let speedCard = cards.first(where: { $0.question.contains("скорость света") }) {
            let answerInlines = MarkdownParser.parseInlines(speedCard.answer, syntax: .allEnabled)
            let hasBoldSpeed = answerInlines.contains(where: { inline in
                if case .bold(let inner) = inline {
                    return inner.contains(where: { child in
                        if case .text(let s) = child { return s == "299 792 458 м/с" }
                        return false
                    })
                }
                return false
            })
            check(hasBoldSpeed, "Expected bold inline token inside flashcard answer")
        } else {
            check(false, "Missing speed-of-light flashcard")
        }

        if let darkMatterCard = cards.first(where: { $0.question.contains("тёмная материя") }) {
            let answerInlines = MarkdownParser.parseInlines(darkMatterCard.answer, syntax: .allEnabled)
            let hasPurpleHighlight = answerInlines.contains(where: { inline in
                if case .highlight(let colorName, _) = inline {
                    return colorName == "purple"
                }
                return false
            })
            check(hasPurpleHighlight, "Expected purple highlight inline token inside flashcard answer")
        } else {
            check(false, "Missing dark-matter flashcard")
        }

        let mermaidBranching = """
        flowchart TD
            A["Красный гигант"] -->|сброс оболочки| B["Белый карлик"]
            A -->|масса больше 8 солнечных| C["Сверхновая"]
        """
        if case .flowchart(let dir, let nodes, let edges) = MermaidParser.parse(mermaidBranching) {
            check(dir == .topDown, "Expected topDown flowchart")
            check(nodes.count == 3, "Expected 3 flowchart nodes")
            check(edges.count == 2, "Expected 2 branching edges")
            check(edges[0].label == "сброс оболочки", "Unexpected first edge label: \(edges[0].label ?? "nil")")
            check(edges[1].label == "масса больше 8 солнечных", "Unexpected second edge label: \(edges[1].label ?? "nil")")
        } else {
            check(false, "Failed to parse branching Mermaid flowchart")
        }
    }

    static func testWatchComposerAndSyncEngine() {
        // 1. WatchBlockComposer: dictation, H1-H3 cycle, whole-block + word-level styling + contiguous merge
        var composer = WatchBlockComposer()
        let hID = composer.appendDictatedText("Идеи на неделю")!
        composer.cycleHeading(blockID: hID) // -> H1
        composer.cycleHeading(blockID: hID) // -> H2

        let bodyID = composer.appendDictatedText("Купить билеты и проверить рюкзак")!
        let words = composer.blocks.first(where: { $0.id == bodyID })!.words
        // Select two consecutive words "Купить" & "билеты" -> bold, and "рюкзак" -> strikethrough
        composer.toggleFormat(.bold, blockID: bodyID, selectedWordIDs: Set([words[0].id, words[1].id]))
        composer.toggleFormat(.strikethrough, blockID: bodyID, selectedWordIDs: Set([words[4].id]))

        let taskID = composer.appendDictatedText("Позвонить куратору")!
        composer.toggleTask(blockID: taskID)
        composer.toggleFormat(.italic, blockID: taskID, selectedWordIDs: [])

        let md = composer.renderMarkdown()
        check(md.contains("## Идеи на неделю"), "Expected H2 heading prefix in rendered Watch Markdown")
        check(md.contains("**Купить билеты** и проверить ~~рюкзак~~"), "Expected merged consecutive bold run and strikethrough word, got: \(md)")
        check(md.contains("- [ ] *Позвонить куратору*"), "Expected italic task line, got: \(md)")
        check(composer.suggestedTitle() == "Идеи на неделю", "Expected suggested title from first heading")

        // 2. WatchSnapshotBuilder: strict encrypted privacy, scope filtering, and cap priority
        let secretEnvelope = try! NoteEncryptionEngine.encrypt(plaintext: "Секретный ключ 12345", password: "pass").markdown
        let inputNotes = [
            WatchSnapshotInputNote(
                relativePath: "Private/Secret.md",
                title: "Secret",
                modifiedAt: Date(),
                isBookmarked: true,
                isDailyNote: false,
                rawMarkdown: secretEnvelope,
                imagePaths: ["secret.png"]
            ),
            WatchSnapshotInputNote(
                relativePath: "Daily/2026-12-15.md",
                title: "2026-12-15",
                modifiedAt: Date().addingTimeInterval(-60),
                isBookmarked: false,
                isDailyNote: true,
                rawMarkdown: "# Today\n- [ ] Call Alex\n![[photo.png]]",
                imagePaths: ["Assets/photo.png"]
            ),
            WatchSnapshotInputNote(
                relativePath: "Archive/Old.md",
                title: "Old",
                modifiedAt: Date().addingTimeInterval(-3600),
                isBookmarked: false,
                isDailyNote: false,
                rawMarkdown: "Plain note"
            )
        ]

        let manifestPlaceholder = WatchSnapshotBuilder.buildManifest(
            vaultName: "Cosmos",
            notes: inputNotes,
            dailyNoteRelativePath: "Daily/2026-12-15.md",
            scope: .activeVault,
            scopeFolder: "",
            lockedPolicy: .showLockedPlaceholder
        )
        check(manifestPlaceholder.notes.count == 3, "Expected all 3 notes with placeholder lock policy")
        if let secretNote = manifestPlaceholder.notes.first(where: { $0.relativePath == "Private/Secret.md" }) {
            check(secretNote.isEncrypted == true, "Encrypted note flag missing")
            check(secretNote.bodyMarkdown == nil, "Encrypted note must never expose bodyMarkdown")
            check(secretNote.imageAssetPaths.isEmpty, "Encrypted note must never expose image paths")
            check(secretNote.openTaskCount == 0, "Encrypted note must report 0 open tasks")
        } else {
            check(false, "Expected encrypted note title placeholder in manifest")
        }
        check(manifestPlaceholder.tasks.count == 1 && manifestPlaceholder.tasks[0].text == "Call Alex", "Expected 1 open task extracted")

        let manifestHidden = WatchSnapshotBuilder.buildManifest(
            vaultName: "Cosmos",
            notes: inputNotes,
            dailyNoteRelativePath: "Daily/2026-12-15.md",
            scope: .specificFolder,
            scopeFolder: "Private",
            lockedPolicy: .hideCompletely
        )
        check(manifestHidden.notes.isEmpty, "Hidden locked note in scoped folder must be completely excluded")

        // 3. Action reconciliation: shifted line fallback, daily append formatting, unique note naming
        let shiftedRaw = "# Daily\nExtra line\n- [ ] Call Alex\n- [ ] Buy milk"
        let toggled = WatchSnapshotBuilder.applyTaskToggle(
            in: shiftedRaw,
            lineNumber: 2,
            expectedText: "Call Alex",
            newCompleted: true
        )
        check(toggled?.contains("- [x] Call Alex") == true, "Expected shifted task checkbox to toggle cleanly")

        let appended = WatchSnapshotBuilder.formatDailyNoteAppend(
            existingContent: "# Daily",
            dictatedMarkdown: "- [ ] Dictated thought"
        )
        check(appended.contains("### ") && appended.contains("- [ ] Dictated thought"), "Expected timestamped daily append")

        let uniqueName = WatchSnapshotBuilder.buildUniqueWatchNoteName(
            suggestedTitle: "Quick Idea",
            existingBasenames: ["Quick Idea", "quick idea 2"]
        )
        check(uniqueName == "Quick Idea 3", "Expected collision-free numbered filename, got: \(uniqueName)")
    }
}
