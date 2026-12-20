//
//  BuiltInPluginRegistry.swift
//  Textra
//
//  Platform-independent registry of built-in plugin modules integrated into Textra.
//

import Foundation

/// Identifiers for built-in modules inspired by popular community plugins.
public nonisolated enum BuiltInPluginID: String, Codable, CaseIterable, Identifiable, Hashable, Sendable {
    case detailsMarkdown
    case dataviewBases
    case tasks
    case calendarPeriodic
    case templater
    case kanban
    case outlinerTablesQuickAdd
    case omnisearchIconizeThemes
    case drawingFlashcards
    case linter
    case webClipper
    case htmlMarkdownConverter
    case semanticSearch
    case voiceNotes
    case mcpBridge

    public var id: String { rawValue }
}

/// Roadmap phase availability for each built-in module.
public nonisolated enum PluginAvailabilityPhase: String, Codable, Sendable {
    case activePhase1 = "Active"
    case activePhase2 = "Active (Phase 2)"
    case activePhase3 = "Active (Phase 3)"
    case activePhase4 = "Active (Phase 4)"
    case activePhase5 = "Active (Phase 5)"
    case plannedPhase2 = "Phase 2"
    case plannedPhase3 = "Phase 3"
    case plannedPhase4 = "Phase 4"
    case plannedPhase5 = "Phase 5"

    public var isCurrentlyActive: Bool {
        self == .activePhase1
            || self == .activePhase2
            || self == .activePhase3
            || self == .activePhase4
            || self == .activePhase5
    }
}

/// Metadata describing a built-in toggleable Textra plugin module.
public nonisolated struct BuiltInPluginDescriptor: Identifiable, Hashable, Sendable {
    public let id: BuiltInPluginID
    public let titleKey: String
    public let descriptionKey: String
    public let defaultTitle: String
    public let defaultDescription: String
    public let systemImage: String
    public let phase: PluginAvailabilityPhase
    public let defaultEnabled: Bool

    public init(
        id: BuiltInPluginID,
        titleKey: String,
        descriptionKey: String,
        defaultTitle: String,
        defaultDescription: String,
        systemImage: String,
        phase: PluginAvailabilityPhase,
        defaultEnabled: Bool = true
    ) {
        self.id = id
        self.titleKey = titleKey
        self.descriptionKey = descriptionKey
        self.defaultTitle = defaultTitle
        self.defaultDescription = defaultDescription
        self.systemImage = systemImage
        self.phase = phase
        self.defaultEnabled = defaultEnabled
    }
}

/// Central catalog of all built-in Textra plugin modules.
public nonisolated enum BuiltInPluginRegistry {
    public static let allPlugins: [BuiltInPluginDescriptor] = [
        BuiltInPluginDescriptor(
            id: .detailsMarkdown,
            titleKey: "plugin.detailsMarkdown.title",
            descriptionKey: "plugin.detailsMarkdown.desc",
            defaultTitle: "HTML Tags & Elements",
            defaultDescription: "Full native HTML5 & legacy tag rendering across Live Preview, Simplified WYSIWYG, and Reading View: semantic inline tags, sections, CSS tables, forms, SVG, MathML, media, <details>, <kbd>, and <u>.",
            systemImage: "chevron.left.forwardslash.chevron.right",
            phase: .activePhase1,
            defaultEnabled: true
        ),
        BuiltInPluginDescriptor(
            id: .omnisearchIconizeThemes,
            titleKey: "plugin.omnisearchIconizeThemes.title",
            descriptionKey: "plugin.omnisearchIconizeThemes.desc",
            defaultTitle: "Omnisearch, Iconize, Folder Notes & Style",
            defaultDescription: "Weighted fuzzy & SQLite3 FTS5 search ranking, custom file/folder icons, Folder Notes, and visual Style Settings.",
            systemImage: "sparkle.magnifyingglass",
            phase: .activePhase5,
            defaultEnabled: true
        ),
        BuiltInPluginDescriptor(
            id: .dataviewBases,
            titleKey: "plugin.dataviewBases.title",
            descriptionKey: "plugin.dataviewBases.desc",
            defaultTitle: "Dataview & Bases",
            defaultDescription: "Live TABLE, LIST, and TASK queries over YAML properties and inline fields (key:: value), plus folder Database views.",
            systemImage: "tablecells",
            phase: .activePhase4,
            defaultEnabled: true
        ),
        BuiltInPluginDescriptor(
            id: .tasks,
            titleKey: "plugin.tasks.title",
            descriptionKey: "plugin.tasks.desc",
            defaultTitle: "Tasks Manager",
            defaultDescription: "Vault-wide task aggregation with due dates, priorities, recurrence rules, and completion tracking.",
            systemImage: "checklist",
            phase: .activePhase4,
            defaultEnabled: true
        ),
        BuiltInPluginDescriptor(
            id: .calendarPeriodic,
            titleKey: "plugin.calendarPeriodic.title",
            descriptionKey: "plugin.calendarPeriodic.desc",
            defaultTitle: "Calendar & Periodic Notes",
            defaultDescription: "Sidebar mini-calendar with note indicators plus Daily, Weekly, Monthly, Quarterly, and Yearly periodic notes.",
            systemImage: "calendar",
            phase: .activePhase4,
            defaultEnabled: true
        ),
        BuiltInPluginDescriptor(
            id: .templater,
            titleKey: "plugin.templater.title",
            descriptionKey: "plugin.templater.desc",
            defaultTitle: "Templater",
            defaultDescription: "Dynamic templates with date math, variables, interactive prompts, cursor placement, and folder auto-apply.",
            systemImage: "doc.badge.gearshape",
            phase: .activePhase4,
            defaultEnabled: true
        ),
        BuiltInPluginDescriptor(
            id: .kanban,
            titleKey: "plugin.kanban.title",
            descriptionKey: "plugin.kanban.desc",
            defaultTitle: "Kanban Boards",
            defaultDescription: "Drag-and-drop Kanban boards stored cleanly inside standard Markdown files.",
            systemImage: "rectangle.split.3x1",
            phase: .activePhase5,
            defaultEnabled: true
        ),
        BuiltInPluginDescriptor(
            id: .outlinerTablesQuickAdd,
            titleKey: "plugin.outlinerTablesQuickAdd.title",
            descriptionKey: "plugin.outlinerTablesQuickAdd.desc",
            defaultTitle: "Outliner, Advanced Tables & QuickAdd",
            defaultDescription: "Bullet hierarchy reordering & branch zoom, visual table formulas (SUM/AVG/MIN/MAX), and QuickAdd capture modal.",
            systemImage: "list.bullet.indent",
            phase: .activePhase5,
            defaultEnabled: true
        ),
        BuiltInPluginDescriptor(
            id: .drawingFlashcards,
            titleKey: "plugin.drawingFlashcards.title",
            descriptionKey: "plugin.drawingFlashcards.desc",
            defaultTitle: "Freehand Drawing & Spaced Repetition",
            defaultDescription: "Built-in vector/freehand sketchpad (.textrasketch) and SuperMemo SM-2 Spaced Repetition flashcards.",
            systemImage: "pencil.and.outline",
            phase: .activePhase5,
            defaultEnabled: true
        ),
        BuiltInPluginDescriptor(
            id: .linter,
            titleKey: "plugin.linter.title",
            descriptionKey: "plugin.linter.desc",
            defaultTitle: "Markdown Linter",
            defaultDescription: "Formats and tidies Markdown notes on demand or on manual save (whitespace, headings, lists, tables, frontmatter tags).",
            systemImage: "wand.and.stars",
            phase: .activePhase5,
            defaultEnabled: true
        ),
        BuiltInPluginDescriptor(
            id: .webClipper,
            titleKey: "plugin.webClipper.title",
            descriptionKey: "plugin.webClipper.desc",
            defaultTitle: "Web Clipper (URL to Markdown)",
            defaultDescription: "Converts web URLs or pasted HTML into clean Pure Markdown or Textra-enhanced notes with optional local images.",
            systemImage: "globe.badge.chevron.backward",
            phase: .activePhase5,
            defaultEnabled: true
        ),
        BuiltInPluginDescriptor(
            id: .htmlMarkdownConverter,
            titleKey: "plugin.htmlMarkdownConverter.title",
            descriptionKey: "plugin.htmlMarkdownConverter.desc",
            defaultTitle: "HTML ↔ Markdown Converter",
            defaultDescription: "Bidirectional converter between overlapping HTML tags and Markdown syntax with Safe Mode attribute preservation, live preview, and batch vault conversion.",
            systemImage: "arrow.left.arrow.right.square",
            phase: .activePhase5,
            defaultEnabled: true
        ),
        BuiltInPluginDescriptor(
            id: .semanticSearch,
            titleKey: "plugin.semanticSearch.title",
            descriptionKey: "plugin.semanticSearch.desc",
            defaultTitle: "Semantic Related Notes (On-device RAG)",
            defaultDescription: "Finds conceptually related notes on-device without exact word matches using Apple NaturalLanguage embeddings, downloadable contextual models, and hybrid lemma scoring.",
            systemImage: "brain.head.profile",
            phase: .activePhase5,
            defaultEnabled: true
        ),
        BuiltInPluginDescriptor(
            id: .voiceNotes,
            titleKey: "plugin.voiceNotes.title",
            descriptionKey: "plugin.voiceNotes.desc",
            defaultTitle: "Voice Notes & Local Dictation",
            defaultDescription: "Record .m4a voice notes and transcribe locally on-device using Apple SpeechAnalyzer (Smart Transcription & Standard Dictation).",
            systemImage: "mic",
            phase: .activePhase5,
            defaultEnabled: false
        ),
        BuiltInPluginDescriptor(
            id: .mcpBridge,
            titleKey: "plugin.mcpBridge.title",
            descriptionKey: "plugin.mcpBridge.desc",
            defaultTitle: "MCP Bridge (Local AI Server)",
            defaultDescription: "Localhost Streamable HTTP Model Context Protocol bridge (127.0.0.1) exposing Search, RAG, Graph, Tasks, Dataview, Canvas, Sketches, Web Clipper, and AI Recovery to local AI agents.",
            systemImage: "antenna.radiowaves.left.and.right",
            phase: .activePhase5,
            defaultEnabled: false
        )
    ]

    public static var defaultEnabledSet: Set<BuiltInPluginID> {
        Set(allPlugins.filter(\.defaultEnabled).map(\.id))
    }
}
