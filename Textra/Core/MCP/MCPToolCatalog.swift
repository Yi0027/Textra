//
//  MCPToolCatalog.swift
//  Textra
//
//  Complete declarative catalog of all 52 Textra MCP tools, their JSON Schemas,
//  permission tiers, tool group ownership, and standard MCP safety annotations.
//

import Foundation

public nonisolated enum MCPToolCatalog {

    private static func schemaObject(
        properties: [String: MCPJSONValue],
        required: [String] = []
    ) -> MCPJSONValue {
        var dict: [String: MCPJSONValue] = [
            "type": .string("object"),
            "properties": .object(properties)
        ]
        if !required.isEmpty {
            dict["required"] = .array(required.map { .string($0) })
        }
        return .object(dict)
    }

    private static func prop(_ type: String, _ description: String, enumValues: [String]? = nil) -> MCPJSONValue {
        var dict: [String: MCPJSONValue] = [
            "type": .string(type),
            "description": .string(description)
        ]
        if let enumValues {
            dict["enum"] = .array(enumValues.map { .string($0) })
        }
        return .object(dict)
    }

    public static let allTools: [MCPToolDefinition] = [
        // MARK: - Group 1: Notes & Active Editor
        MCPToolDefinition(
            name: "get_vault_info",
            description: "Returns metadata about the currently open Textra vault, file counts, enabled plugins, and active MCP permissions.",
            group: .notesAndEditor,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Get Vault Info", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [:])
        ),
        MCPToolDefinition(
            name: "list_files",
            description: "Lists visible files in the active vault (respecting Vault hidden rules and MCP scope filters), optionally filtered by folder or kind.",
            group: .notesAndEditor,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "List Vault Files", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [
                "folder": prop("string", "Optional folder relative path prefix to restrict results."),
                "kind": prop("string", "Optional file kind filter.", enumValues: ["all", "markdown", "canvas", "sketch", "image", "pdf"]),
                "limit": prop("integer", "Maximum number of files to return (default 200, max 500).")
            ])
        ),
        MCPToolDefinition(
            name: "read_note",
            description: "Reads a Markdown note's raw text, YAML frontmatter properties, headings outline, total line count, tags, and ^block-id anchors. For huge notes, prefer read_note_outline + read_note_section or pass max_lines.",
            group: .notesAndEditor,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Read Note", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the Markdown note (e.g. 'Projects/Alpha.md')."),
                    "max_lines": prop("integer", "Optional line limit from the top of the file (1..5000). Useful for previewing giant notes without loading everything.")
                ],
                required: ["relative_path"]
            )
        ),
        MCPToolDefinition(
            name: "read_note_outline",
            description: "Reads only the structural outline (frontmatter, tags, heading tree with exact start/end line numbers, line counts, child counts, and ^block-id anchors) without loading the full note body. Ideal before read_note_section on large files.",
            group: .notesAndEditor,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Read Note Outline", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the Markdown note."),
                    "max_depth": prop("integer", "Optional maximum heading level to return (1..6, e.g. 2 returns only # and ##).")
                ],
                required: ["relative_path"]
            )
        ),
        MCPToolDefinition(
            name: "read_note_section",
            description: "Reads a targeted slice of a Markdown note without loading the full file: (1) by heading or heading_line with optional subheading_depth to cap nested subsections, (2) by 1-based start_line/end_line range, or (3) by ^block-id.",
            group: .notesAndEditor,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Read Note Section / Lines / Block", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the Markdown note."),
                    "heading": prop("string", "Heading text to extract (supports 'Parent > Child' path; ignores leading '#' marks)."),
                    "heading_line": prop("integer", "Exact 1-based line number of a heading (from read_note_outline), useful when duplicate heading titles exist."),
                    "subheading_depth": prop("integer", "Depth of subheadings to include inside the section: 0 = only content before the first subheading, 1 = include direct child headings, omitted = full section."),
                    "start_line": prop("integer", "1-based inclusive start line (for line-range reading)."),
                    "end_line": prop("integer", "1-based inclusive end line (optional; defaults to start_line + 499, max 1000 lines per call)."),
                    "block_id": prop("string", "Anchored ^block-id (with or without leading '^') to extract a specific block.")
                ],
                required: ["relative_path"]
            )
        ),
        MCPToolDefinition(
            name: "get_active_note",
            description: "Returns the currently open and focused file in Textra's editor, including any unsaved edits.",
            group: .notesAndEditor,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Get Active Note", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [:])
        ),
        MCPToolDefinition(
            name: "get_recent_changes",
            description: "Returns the most recently modified visible files in the active vault sorted newest-first.",
            group: .notesAndEditor,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Get Recent Changes", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [
                "limit": prop("integer", "Maximum number of recent files to return (default 15, max 100).")
            ])
        ),

        // MARK: - Group 2: Search & Semantic RAG
        MCPToolDefinition(
            name: "search_notes",
            description: "Searches visible vault notes using Textra's SQLite FTS5 Omnisearch engine (supports tag:, path:, prop: operators).",
            group: .searchAndRAG,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Search Notes (FTS5)", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "query": prop("string", "Search query string or Omnisearch operators."),
                    "folder": prop("string", "Optional folder relative path prefix filter."),
                    "limit": prop("integer", "Maximum number of matches (default 25, max 100).")
                ],
                required: ["query"]
            )
        ),
        MCPToolDefinition(
            name: "semantic_search",
            description: "Finds conceptually related notes using Textra's on-device NaturalLanguage embeddings and hybrid lemma scoring, without requiring exact word matches.",
            group: .searchAndRAG,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Semantic Related Notes (RAG)", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [
                "query": prop("string", "Free-text topic or concept to match semantically."),
                "relative_path": prop("string", "Alternatively, find notes semantically similar to an existing note path."),
                "limit": prop("integer", "Maximum number of related notes (default 8, max 30).")
            ])
        ),

        // MARK: - Group 3: Graph & Links
        MCPToolDefinition(
            name: "get_note_links",
            description: "Returns outgoing [[wikilinks]], incoming backlinks with line context, and tags for a given note.",
            group: .graphAndLinks,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Get Note Links & Backlinks", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the Markdown note.")
                ],
                required: ["relative_path"]
            )
        ),
        MCPToolDefinition(
            name: "list_tags",
            description: "Lists all tags found across visible notes with occurrence counts, optionally filtered by prefix.",
            group: .graphAndLinks,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "List Vault Tags", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [
                "prefix": prop("string", "Optional tag prefix filter (without leading '#').")
            ])
        ),

        // MARK: - Group 4: Tasks & Dataview
        MCPToolDefinition(
            name: "list_tasks",
            description: "Aggregates checklist tasks across visible notes with due dates, priorities, recurrence rules, and line numbers.",
            group: .tasksAndDataview,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "List Vault Tasks", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [
                "status": prop("string", "Task completion status filter.", enumValues: ["all", "open", "completed"]),
                "priority": prop("string", "Priority filter.", enumValues: ["high", "medium", "normal", "low"]),
                "tag": prop("string", "Filter tasks containing this tag."),
                "query": prop("string", "Optional Tasks query expression (e.g. 'not done')."),
                "limit": prop("integer", "Maximum number of tasks (default 100, max 300).")
            ])
        ),
        MCPToolDefinition(
            name: "run_dataview_query",
            description: "Executes a Textra Dataview query (TABLE, LIST, or TASK) across visible notes' YAML frontmatter and inline fields (key:: value).",
            group: .tasksAndDataview,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Run Dataview Query", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "query": prop("string", "Dataview query text, e.g. 'TABLE status, priority FROM Projects SORT priority DESC'."),
                    "limit": prop("integer", "Maximum rows returned (default 200, max 500).")
                ],
                required: ["query"]
            )
        ),
        MCPToolDefinition(
            name: "toggle_task",
            description: "Sets or toggles a checklist task's completion status at a given 1-based line number (automatically creating the next recurring task when applicable). Captures an AI Recovery snapshot.",
            group: .tasksAndDataview,
            minimumPermission: .fullReadWrite,
            annotations: MCPToolAnnotations(title: "Toggle or Set Task Completion", readOnlyHint: false, destructiveHint: false, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the Markdown note."),
                    "line_number": prop("integer", "1-based line number of the task item."),
                    "completed": prop("boolean", "Optional explicit target state (true = mark done, false = mark open). Omit to toggle current state.")
                ],
                required: ["relative_path", "line_number"]
            )
        ),

        // MARK: - Group 5: Writing, Periodic Notes, Templates & Linter
        MCPToolDefinition(
            name: "create_note",
            description: "Creates a new Markdown note (optionally from a template) and records a 'created' AI Recovery snapshot.",
            group: .writingAndTemplates,
            minimumPermission: .readAppendCreate,
            annotations: MCPToolAnnotations(title: "Create Note", readOnlyHint: false, destructiveHint: false, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "title": prop("string", "Title or filename for the new note ('.md' appended automatically if omitted)."),
                    "folder": prop("string", "Optional vault-relative target folder."),
                    "content": prop("string", "Optional initial Markdown content."),
                    "template_path": prop("string", "Optional vault-relative path to a Templater note to apply."),
                    "variables": prop("object", "Optional key-value map answering <% tp.system.prompt(...) %> fields when template_path is provided.")
                ],
                required: ["title"]
            )
        ),
        MCPToolDefinition(
            name: "append_to_note",
            description: "Appends Markdown content to an existing note (at the end or immediately under a specific heading). Captures an AI Recovery snapshot.",
            group: .writingAndTemplates,
            minimumPermission: .readAppendCreate,
            annotations: MCPToolAnnotations(title: "Append to Note", readOnlyHint: false, destructiveHint: false, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of an existing Markdown note."),
                    "content": prop("string", "Markdown content to append."),
                    "heading": prop("string", "Optional heading text under which to insert the appended content.")
                ],
                required: ["relative_path", "content"]
            )
        ),
        MCPToolDefinition(
            name: "create_periodic_note",
            description: "Opens or creates a Daily, Weekly, Monthly, Quarterly, or Yearly periodic note via PeriodicNotesEngine and optionally appends content. Captures an AI Recovery snapshot.",
            group: .writingAndTemplates,
            minimumPermission: .readAppendCreate,
            annotations: MCPToolAnnotations(title: "Create / Append Periodic Note", readOnlyHint: false, destructiveHint: false, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "granularity": prop("string", "Periodic cadence.", enumValues: ["daily", "weekly", "monthly", "quarterly", "yearly"]),
                    "date": prop("string", "Optional date in YYYY-MM-DD format (defaults to today)."),
                    "append_content": prop("string", "Optional Markdown content to append to the periodic note.")
                ],
                required: ["granularity"]
            )
        ),
        MCPToolDefinition(
            name: "list_templates",
            description: "Lists available Markdown templates inside the configured Templates folder along with their Templater prompt placeholders.",
            group: .writingAndTemplates,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "List Templates", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [:])
        ),
        MCPToolDefinition(
            name: "create_note_from_template",
            description: "Renders a Templater template with date math, title, and variable prompt answers to create a new Markdown note. Captures an AI Recovery snapshot.",
            group: .writingAndTemplates,
            minimumPermission: .readAppendCreate,
            annotations: MCPToolAnnotations(title: "Create Note from Template", readOnlyHint: false, destructiveHint: false, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "title": prop("string", "Title/filename of the note to create."),
                    "template_path": prop("string", "Vault-relative path to the template Markdown file."),
                    "folder": prop("string", "Optional target folder relative path."),
                    "variables": prop("object", "Optional key-value map answering <% tp.system.prompt(...) %> fields.")
                ],
                required: ["title", "template_path"]
            )
        ),
        MCPToolDefinition(
            name: "update_note",
            description: "Replaces the full content of an existing Markdown note OR performs targeted literal find-and-replace. Captures an AI Recovery snapshot beforehand.",
            group: .writingAndTemplates,
            minimumPermission: .fullReadWrite,
            annotations: MCPToolAnnotations(title: "Update Note", readOnlyHint: false, destructiveHint: true, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of an existing Markdown note."),
                    "content": prop("string", "Full replacement Markdown text (mutually exclusive with find/replace)."),
                    "find": prop("string", "Exact substring to replace inside the note."),
                    "replace": prop("string", "Replacement text for 'find'.")
                ],
                required: ["relative_path"]
            )
        ),
        MCPToolDefinition(
            name: "patch_block",
            description: "Updates a specific block anchored by ^block-id while synchronizing bidirectional ![[Note#^block-id]] embeds. Captures an AI Recovery snapshot beforehand.",
            group: .writingAndTemplates,
            minimumPermission: .fullReadWrite,
            annotations: MCPToolAnnotations(title: "Patch Synced Block", readOnlyHint: false, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the source note containing the block."),
                    "block_id": prop("string", "Block ID (with or without leading '^')."),
                    "new_content": prop("string", "Updated block Markdown content (block ID is preserved automatically).")
                ],
                required: ["relative_path", "block_id", "new_content"]
            )
        ),
        MCPToolDefinition(
            name: "lint_note",
            description: "Formats a Markdown note using Textra's MarkdownLinterEngine according to user Linter settings. Captures an AI Recovery snapshot beforehand.",
            group: .writingAndTemplates,
            minimumPermission: .fullReadWrite,
            annotations: MCPToolAnnotations(title: "Lint Markdown Note", readOnlyHint: false, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the Markdown note.")
                ],
                required: ["relative_path"]
            )
        ),
        MCPToolDefinition(
            name: "rename_file",
            description: "Renames a note, canvas, or sketch in-place within its current folder, rewriting [[wikilinks]] across the vault. Captures an AI Recovery snapshot.",
            group: .writingAndTemplates,
            minimumPermission: .fullReadWrite,
            annotations: MCPToolAnnotations(title: "Rename File", readOnlyHint: false, destructiveHint: false, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Current vault-relative file path."),
                    "new_name": prop("string", "New filename (must not contain '/' or path separators).")
                ],
                required: ["relative_path", "new_name"]
            )
        ),
        MCPToolDefinition(
            name: "move_file",
            description: "Moves a note, canvas, or sketch into another vault folder (auto-creating destination directories if needed), rewriting [[wikilinks]] across the vault. Captures an AI Recovery snapshot.",
            group: .writingAndTemplates,
            minimumPermission: .fullReadWrite,
            annotations: MCPToolAnnotations(title: "Move File", readOnlyHint: false, destructiveHint: false, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Current vault-relative file path."),
                    "destination_folder": prop("string", "Destination folder relative path (pass '' for vault root).")
                ],
                required: ["relative_path", "destination_folder"]
            )
        ),
        MCPToolDefinition(
            name: "trash_file",
            description: "Moves a visible vault file (.md, .canvas, or .textrasketch) to the macOS Trash. Captures a 'deleted' AI Recovery snapshot beforehand.",
            group: .writingAndTemplates,
            minimumPermission: .fullReadWrite,
            requiresTrashDeletionFlag: true,
            annotations: MCPToolAnnotations(title: "Move File to Trash", readOnlyHint: false, destructiveHint: true, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the file to move to Trash.")
                ],
                required: ["relative_path"]
            )
        ),

        // MARK: - Group 6: Bookmarks / Favorites
        MCPToolDefinition(
            name: "list_bookmarks",
            description: "Lists visible files currently starred/bookmarked in the active vault.",
            group: .bookmarks,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "List Bookmarks", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [:])
        ),
        MCPToolDefinition(
            name: "set_bookmark",
            description: "Adds or removes a visible vault file from Favorites / Bookmarks.",
            group: .bookmarks,
            minimumPermission: .readAppendCreate,
            annotations: MCPToolAnnotations(title: "Set Bookmark Status", readOnlyHint: false, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the file to star or unstar."),
                    "bookmarked": prop("boolean", "True to add to favorites, false to remove.")
                ],
                required: ["relative_path", "bookmarked"]
            )
        ),

        // MARK: - Group 7: Canvas Boards & Sketches
        MCPToolDefinition(
            name: "read_canvas",
            description: "Reads a .canvas board in JSON Canvas 1.0 format, returning all nodes and connecting edges.",
            group: .canvasAndSketch,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Read Canvas Board", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path to a .canvas file.")
                ],
                required: ["relative_path"]
            )
        ),
        MCPToolDefinition(
            name: "edit_canvas",
            description: "Creates or edits a .canvas board (add/update/remove text, file, link, group nodes and edges). Server generates safe IDs, returns 'temp_id_map', and remembers 'temp_id' mappings across calls for the same canvas during the session. Captures an AI Recovery snapshot.",
            group: .canvasAndSketch,
            minimumPermission: .readAppendCreate,
            annotations: MCPToolAnnotations(title: "Edit Canvas Board", readOnlyHint: false, destructiveHint: false, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the .canvas file."),
                    "operation": prop("string", "Canvas edit operation.", enumValues: ["create", "add_nodes", "add_edges", "update_nodes", "remove_nodes", "remove_edges", "replace"]),
                    "nodes": prop("array", "Array of JSON Canvas node objects (x, y, width, height, type, text/file/url/label, color, optional temp_id or id for update)."),
                    "edges": prop("array", "Array of JSON Canvas edge objects (fromNode, toNode, fromSide, toSide, fromEnd, toEnd, label, color)."),
                    "node_ids": prop("array", "Array of node IDs for remove_nodes."),
                    "edge_ids": prop("array", "Array of edge IDs for remove_edges.")
                ],
                required: ["relative_path", "operation"]
            )
        ),
        MCPToolDefinition(
            name: "read_sketch",
            description: "Reads a .textrasketch file, returning vector/freehand elements, Image Occlusion masks, backgroundImagePath, and deckTag.",
            group: .canvasAndSketch,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Read Sketch", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path to a .textrasketch file.")
                ],
                required: ["relative_path"]
            )
        ),
        MCPToolDefinition(
            name: "edit_sketch",
            description: "Creates or edits a .textrasketch file (shapes, lines, arrows, text, freehand, Image Occlusion masks, deckTag). Server assigns element UUIDs. Captures an AI Recovery snapshot.",
            group: .canvasAndSketch,
            minimumPermission: .readAppendCreate,
            annotations: MCPToolAnnotations(title: "Edit Sketch", readOnlyHint: false, destructiveHint: false, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the .textrasketch file."),
                    "operation": prop("string", "Sketch edit operation.", enumValues: ["create", "add_elements", "update_elements", "remove_elements", "update_metadata"]),
                    "elements": prop("array", "Array of SketchElement objects (kind: rectangle/ellipse/diamond/line/arrow/text/freehand/occlusion, x, y, width, height, points, text, strokeColor, fillColor, strokeWidth, occlusionIndex, occlusionHint)."),
                    "element_ids": prop("array", "Array of UUID strings for remove_elements."),
                    "deck_tag": prop("string", "Optional Spaced Repetition deckTag metadata."),
                    "occlusion_hide_all": prop("boolean", "Optional occlusionHideAll mode flag.")
                ],
                required: ["relative_path", "operation"]
            )
        ),

        // MARK: - Group 8: Flashcards
        MCPToolDefinition(
            name: "create_flashcard",
            description: "Appends a Spaced Repetition flashcard (Q :: A, multiline :::, or Cloze {{c1::...}}) to a Markdown note and ensures deck tag presence. Captures an AI Recovery snapshot.",
            group: .flashcards,
            minimumPermission: .readAppendCreate,
            annotations: MCPToolAnnotations(title: "Create Flashcard", readOnlyHint: false, destructiveHint: false, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the target Markdown note."),
                    "kind": prop("string", "Flashcard syntax format.", enumValues: ["singleLine", "multiLine", "cloze"]),
                    "front": prop("string", "Question prompt (for singleLine / multiLine)."),
                    "back": prop("string", "Answer text (for singleLine / multiLine)."),
                    "cloze_text": prop("string", "Full cloze sentence containing {{c1::...}} (when kind == 'cloze')."),
                    "deck_tag": prop("string", "Optional deck tag name without '#' (default 'flashcards'; custom names are normalized to 'flashcards/<deck_tag>' for Obsidian Spaced Repetition compatibility).")
                ],
                required: ["relative_path", "kind"]
            )
        ),

        // MARK: - Group 9: Web Clipper
        MCPToolDefinition(
            name: "clip_web_page",
            description: "Downloads a public web page (SSRF-safe, redirects validated) or converts supplied HTML into a clean Pure or Textra-enhanced Markdown note saved in the vault. Captures a 'created' AI Recovery snapshot.",
            group: .webClipper,
            minimumPermission: .readAppendCreate,
            requiresWebClipperPlugin: true,
            annotations: MCPToolAnnotations(title: "Web Clipper (URL to Markdown)", readOnlyHint: false, destructiveHint: false, idempotentHint: false, openWorldHint: true),
            inputSchema: schemaObject(properties: [
                "url": prop("string", "Public https:// or http:// URL to fetch and clip."),
                "html": prop("string", "Optional raw HTML content (used directly without network fetch)."),
                "mode": prop("string", "Conversion mode (default uses user's Web Clipper setting).", enumValues: ["pureMarkdown", "textraEnhanced"]),
                "folder": prop("string", "Optional target folder relative path (defaults to Web Clipper targetFolder)."),
                "title": prop("string", "Optional custom note title / filename."),
                "include_frontmatter": prop("boolean", "Whether to include YAML metadata frontmatter."),
                "download_images": prop("boolean", "Whether to download public remote images into Assets/ locally.")
            ])
        ),

        // MARK: - Group 10: Extended Vault, Properties, Kanban, Flashcards, Graph, OCR, Navigation & Safe Recovery
        MCPToolDefinition(
            name: "list_folders",
            description: "Lists all visible folders (including empty folders) inside the active vault.",
            group: .notesAndEditor,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "List Folders", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [
                "parent_folder": prop("string", "Optional parent folder relative path filter.")
            ])
        ),
        MCPToolDefinition(
            name: "create_folder",
            description: "Creates a new folder (supports nested paths like 'Projects/2026/Q4') inside the active vault.",
            group: .writingAndTemplates,
            minimumPermission: .readAppendCreate,
            annotations: MCPToolAnnotations(title: "Create Folder", readOnlyHint: false, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "folder_path": prop("string", "Vault-relative path of the folder to create.")
                ],
                required: ["folder_path"]
            )
        ),
        MCPToolDefinition(
            name: "delete_empty_folder",
            description: "Moves an empty visible folder to macOS Trash (fails safely if the folder contains any files or subfolders).",
            group: .writingAndTemplates,
            minimumPermission: .fullReadWrite,
            requiresTrashDeletionFlag: true,
            annotations: MCPToolAnnotations(title: "Delete Empty Folder", readOnlyHint: false, destructiveHint: true, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "folder_path": prop("string", "Vault-relative path of the empty folder to move to Trash.")
                ],
                required: ["folder_path"]
            )
        ),
        MCPToolDefinition(
            name: "open_note",
            description: "Opens a visible note, canvas, or sketch in Textra's active editor tab, optionally scrolling to a 1-based line number.",
            group: .notesAndEditor,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Open File in Editor", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the file to open."),
                    "line_number": prop("integer", "Optional 1-based line number to scroll to.")
                ],
                required: ["relative_path"]
            )
        ),
        MCPToolDefinition(
            name: "update_properties",
            description: "Updates or removes structured YAML frontmatter properties of a Markdown note while preserving its Markdown body verbatim. Captures an AI Recovery snapshot beforehand.",
            group: .writingAndTemplates,
            minimumPermission: .fullReadWrite,
            annotations: MCPToolAnnotations(title: "Update YAML Properties", readOnlyHint: false, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the Markdown note."),
                    "set": prop("object", "Key-value map of YAML properties to set or update (supports strings, numbers, booleans, and string arrays)."),
                    "remove": prop("array", "Optional list of YAML property names to remove.")
                ],
                required: ["relative_path"]
            )
        ),
        MCPToolDefinition(
            name: "read_kanban",
            description: "Parses a Markdown-backed Kanban board ('kanban-plugin: board') into structured columns and cards.",
            group: .tasksAndDataview,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Read Kanban Board", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path to a Kanban Markdown file.")
                ],
                required: ["relative_path"]
            )
        ),
        MCPToolDefinition(
            name: "edit_kanban",
            description: "Creates or edits a Markdown Kanban board (create board, add/rename/delete columns, add/move/toggle/update/delete cards). Captures an AI Recovery snapshot.",
            group: .tasksAndDataview,
            minimumPermission: .readAppendCreate,
            annotations: MCPToolAnnotations(title: "Edit Kanban Board", readOnlyHint: false, destructiveHint: false, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the Kanban note."),
                    "operation": prop("string", "Kanban operation.", enumValues: ["create", "add_column", "rename_column", "delete_column", "add_card", "move_card", "toggle_card", "update_card", "delete_card"]),
                    "columns": prop("array", "Initial column titles when operation == 'create'."),
                    "column_title": prop("string", "Target column title (for add_column, add_card, rename_column, delete_column)."),
                    "new_column_title": prop("string", "New column title when operation == 'rename_column'."),
                    "target_column_title": prop("string", "Destination column title when operation == 'move_card'."),
                    "card_id": prop("string", "UUID string of an existing card (for move/toggle/update/delete_card)."),
                    "card_title": prop("string", "Card title text (for add_card or update_card)."),
                    "target_index": prop("integer", "Optional 0-based destination card index for move_card.")
                ],
                required: ["relative_path", "operation"]
            )
        ),
        MCPToolDefinition(
            name: "list_flashcards",
            description: "Lists Spaced Repetition flashcards (Markdown Q::A, Cloze, and .textrasketch Image Occlusion) along with SM-2 scheduling status and deck counts.",
            group: .flashcards,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "List Flashcards & Decks", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [
                "due_only": prop("boolean", "If true, returns only cards currently due for review."),
                "deck_tag": prop("string", "Optional deck tag filter without leading '#'."),
                "limit": prop("integer", "Maximum cards returned (default 100, max 300).")
            ])
        ),
        MCPToolDefinition(
            name: "review_flashcard",
            description: "Records an SM-2 review rating for a flashcard and updates its next interval and ease factor.",
            group: .flashcards,
            minimumPermission: .readAppendCreate,
            annotations: MCPToolAnnotations(title: "Record Flashcard Review", readOnlyHint: false, destructiveHint: false, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "card_id": prop("string", "Unique FlashcardItem ID returned by list_flashcards."),
                    "rating": prop("string", "Recall rating.", enumValues: ["again", "hard", "good", "easy"])
                ],
                required: ["card_id", "rating"]
            )
        ),
        MCPToolDefinition(
            name: "list_recovery_snapshots",
            description: "Read-only listing of saved File Recovery snapshots (AI and user snapshots) for visible files. Snapshots cannot be modified or deleted via MCP.",
            group: .notesAndEditor,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "List Recovery Snapshots", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [
                "relative_path": prop("string", "Optional vault-relative file path to inspect."),
                "ai_only": prop("boolean", "If true (default), lists only AI-originated snapshots."),
                "limit": prop("integer", "Maximum snapshots returned (default 50, max 200).")
            ])
        ),
        MCPToolDefinition(
            name: "restore_snapshot",
            description: "Restores a visible file to a specific recovery snapshot ID. Always captures a safety backup snapshot of the current state BEFORE restoring, and never deletes or modifies existing snapshots.",
            group: .writingAndTemplates,
            minimumPermission: .fullReadWrite,
            annotations: MCPToolAnnotations(title: "Restore Recovery Snapshot", readOnlyHint: false, destructiveHint: true, idempotentHint: false),
            inputSchema: schemaObject(
                properties: [
                    "relative_path": prop("string", "Vault-relative path of the file to restore."),
                    "snapshot_id": prop("string", "Snapshot ID returned by list_recovery_snapshots.")
                ],
                required: ["relative_path", "snapshot_id"]
            )
        ),
        MCPToolDefinition(
            name: "get_graph_stats",
            description: "Analyzes the vault knowledge graph to report node/edge counts, orphan notes (zero links), top hub notes by degree, and unresolved wikilinks.",
            group: .graphAndLinks,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Get Graph Stats & Orphans", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [
                "limit": prop("integer", "Max items per list (orphans, top hubs, unresolved links; default 25, max 100).")
            ])
        ),
        MCPToolDefinition(
            name: "search_ocr",
            description: "Searches OCR-indexed text inside vault images and PDF documents via Vision/PDFKit.",
            group: .searchAndRAG,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Search Image & PDF OCR", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "query": prop("string", "Literal text or regular expression to match inside indexed images and PDFs."),
                    "is_regex": prop("boolean", "Interpret query as a regular expression (default false)."),
                    "case_sensitive": prop("boolean", "Match case (default false)."),
                    "limit": prop("integer", "Maximum hits returned (default 25, max 100).")
                ],
                required: ["query"]
            )
        ),
        MCPToolDefinition(
            name: "grep_vault",
            description: "Performs line-by-line literal or regular-expression grep across visible vault files (or a single file/folder), returning exact line numbers and optional context lines.",
            group: .searchAndRAG,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Grep Vault Lines", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(
                properties: [
                    "pattern": prop("string", "Literal substring or regular expression pattern to search for."),
                    "is_regex": prop("boolean", "Interpret pattern as NSRegularExpression (default false)."),
                    "case_sensitive": prop("boolean", "Case-sensitive matching (default false)."),
                    "folder": prop("string", "Optional folder relative path prefix to restrict grep."),
                    "relative_path": prop("string", "Optional single file relative path to grep inside."),
                    "context_lines": prop("integer", "Lines of context before and after each hit (0..5, default 0)."),
                    "max_matches": prop("integer", "Maximum total matches returned (default 50, max 200)."),
                    "max_matches_per_file": prop("integer", "Maximum matches returned per file (default 20, max 100).")
                ],
                required: ["pattern"]
            )
        ),
        MCPToolDefinition(
            name: "list_sources",
            description: "Lists all Textra Sources (already-connected vaults with user-authorized bookmarks) and indicates which Source is currently active.",
            group: .notesAndEditor,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "List Connected Sources", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [:])
        ),
        MCPToolDefinition(
            name: "switch_source",
            description: "Switches Textra's active Source to another already-connected Source by source_id or name. Requires 'Allow switching active Source' permission in MCP Bridge settings.",
            group: .appUIAndSettings,
            minimumPermission: .readOnly,
            requiresSourceSwitchingFlag: true,
            annotations: MCPToolAnnotations(title: "Switch Active Source", readOnlyHint: false, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [
                "source_id": prop("string", "UUID string of a connected Source from list_sources."),
                "name": prop("string", "Case-insensitive name of a connected Source from list_sources.")
            ])
        ),
        MCPToolDefinition(
            name: "get_app_ui_state",
            description: "Inspects Textra's current visible UI state (active note, open tabs, editor/preview modes, center workspace view, sidebars, split pane) and safe appearance/editor/plugin preferences (never exposes MCP config or secrets).",
            group: .appUIAndSettings,
            minimumPermission: .readOnly,
            annotations: MCPToolAnnotations(title: "Get App UI & Settings State", readOnlyHint: true, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [:])
        ),
        MCPToolDefinition(
            name: "control_app_ui",
            description: "Controls Textra's live UI (switch active note/line, editor mode, livePreview/rawSource/reading view, center view, sidebars, split panes). Requires 'Allow controlling App UI & Settings' permission.",
            group: .appUIAndSettings,
            minimumPermission: .readOnly,
            requiresAppUIControlFlag: true,
            annotations: MCPToolAnnotations(title: "Control App UI", readOnlyHint: false, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [
                "open_note_path": prop("string", "Optional vault-relative path of a note to open/focus on screen."),
                "line_number": prop("integer", "Optional 1-based line number to scroll to when opening open_note_path."),
                "editor_mode": prop("string", "Top-level editor mode.", enumValues: ["standard", "simplified"]),
                "standard_sub_mode": prop("string", "Standard editor view mode (automatically sets editor_mode to standard).", enumValues: ["livePreview", "rawSource", "reading"]),
                "center_mode": prop("string", "Center workspace view.", enumValues: ["editor", "globalGraph", "tasksDashboard", "bases", "flashcards"]),
                "bases_folder": prop("string", "Optional folder relative path when center_mode is 'bases' ('' for vault root)."),
                "left_sidebar_visible": prop("boolean", "Show or hide left sidebar."),
                "left_sidebar_tab": prop("string", "Active left sidebar tab.", enumValues: ["explorer", "search", "tags", "calendar", "bookmarks"]),
                "right_sidebar_visible": prop("boolean", "Show or hide right sidebar."),
                "right_sidebar_tab": prop("string", "Active right sidebar tab.", enumValues: ["outline", "backlinks", "outgoingLinks", "related", "localGraph", "properties"]),
                "split_mode": prop("string", "Split-pane configuration.", enumValues: ["none", "linkedPreview", "secondaryNote"]),
                "secondary_note_path": prop("string", "Required vault-relative note path when split_mode is 'secondaryNote'."),
                "split_orientation": prop("string", "Split orientation.", enumValues: ["horizontal", "vertical"])
            ])
        ),
        MCPToolDefinition(
            name: "update_app_settings",
            description: "Updates allowed Textra appearance, editor typography, syntax, linter, and built-in plugin preferences. Strictly forbids modifying MCP Bridge or Vault privacy settings. Requires 'Allow controlling App UI & Settings' permission.",
            group: .appUIAndSettings,
            minimumPermission: .readOnly,
            requiresAppUIControlFlag: true,
            annotations: MCPToolAnnotations(title: "Update Safe App Settings", readOnlyHint: false, destructiveHint: false, idempotentHint: true),
            inputSchema: schemaObject(properties: [
                "theme_preset": prop("string", "Visual color theme preset.", enumValues: ["system", "obsidianDark", "warmPaper", "midnightInk"]),
                "accent_color": prop("string", "App accent color.", enumValues: ["system", "purple", "blue", "teal", "green", "orange", "pink", "red"]),
                "surface_mode": prop("string", "Toolbar/sidebar surface material.", enumValues: ["liquidGlass", "standardBlur"]),
                "compact_sidebar": prop("boolean", "Enable or disable compact sidebar spacing."),
                "default_editor_mode": prop("string", "Default editor mode for newly opened notes.", enumValues: ["standard", "simplified"]),
                "default_standard_sub_mode": prop("string", "Default Standard sub-mode.", enumValues: ["livePreview", "rawSource", "reading"]),
                "editor_font_family": prop("string", "Editor font family.", enumValues: ["system", "serif", "rounded", "monospaced"]),
                "editor_font_size": prop("number", "Editor base font size in points (clamped 11..28)."),
                "editor_line_spacing": prop("number", "Editor line spacing (clamped 1.0..12.0)."),
                "editor_max_width": prop("number", "Readable column max width in points (clamped 520..1200)."),
                "heading_scale": prop("number", "Heading scale multiplier (clamped 0.85..1.4)."),
                "show_line_numbers_in_raw_mode": prop("boolean", "Show line numbers in Raw Source mode."),
                "enable_folder_notes": prop("boolean", "Enable Folder Notes (<Folder>/<Folder>.md)."),
                "syntax_extensions": prop("object", "Optional object of boolean syntax flags: is_enabled, colored_highlights, super_sub_script, keyboard_tags, details_blocks, multi_column_blocks, interactive_widgets."),
                "linter_settings": prop("object", "Optional object of boolean linter flags: lint_on_manual_save, trim_trailing_whitespace, preserve_two_space_hard_breaks, collapse_multiple_blank_lines, ensure_single_trailing_newline, normalize_heading_spacing, normalize_bullet_list_markers, align_markdown_tables, normalize_frontmatter_tags, update_modified_timestamp."),
                "plugins": prop("object", "Map of built-in plugin ID -> boolean (e.g. {\"tasks\": true, \"linter\": false}). 'mcpBridge' is strictly forbidden.")
            ])
        )
    ]

    public static func tool(named name: String) -> MCPToolDefinition? {
        allTools.first { $0.name == name }
    }

    /// Returns tools visible to MCP clients given current settings and plugin availability.
    public static func visibleTools(
        for settings: MCPBridgeSettings,
        webClipperPluginEnabled: Bool
    ) -> [MCPToolDefinition] {
        allTools.filter { def in
            isToolPermitted(def, settings: settings, webClipperPluginEnabled: webClipperPluginEnabled) == nil
        }
    }

    /// Returns nil if permitted, or an actionable denial message explaining why access is blocked.
    public static func isToolPermitted(
        _ def: MCPToolDefinition,
        settings: MCPBridgeSettings,
        webClipperPluginEnabled: Bool
    ) -> String? {
        guard settings.enabledToolGroups.contains(def.group) else {
            return "Tool group '\(def.group.displayTitle)' is disabled in Textra MCP Bridge settings."
        }
        guard settings.permissionMode.satisfies(def.minimumPermission) else {
            return "Tool '\(def.name)' requires '\(def.minimumPermission.displayTitle)' permission (current mode: '\(settings.permissionMode.displayTitle)')."
        }
        if def.requiresTrashDeletionFlag && !settings.allowTrashDeletion {
            return "Moving files to Trash via MCP is disabled ('Allow moving files to Trash' is off)."
        }
        if def.requiresWebClipperPlugin && !webClipperPluginEnabled {
            return "The built-in Web Clipper plugin is currently disabled in Textra Settings."
        }
        if def.requiresSourceSwitchingFlag && !settings.allowSourceSwitching {
            return "Switching active Sources via MCP is disabled ('Allow switching active Source' is off)."
        }
        if def.requiresAppUIControlFlag && !settings.allowAppUIAndSettingsControl {
            return "Controlling App UI & Settings via MCP is disabled ('Allow controlling App UI & Settings' is off)."
        }
        return nil
    }
}
