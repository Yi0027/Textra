# Design Inspiration & Clean-Room Architecture

**Textra** is a clean-room, native Swift macOS (with iOS/iPadOS-ready Core) knowledge base and Markdown workstation. No third-party source code or proprietary code is copied; every subsystem in Textra is independently designed and implemented using Apple system frameworks (`SwiftUI`, `AppKit`, `Foundation`, `UniformTypeIdentifiers`, `PDFKit`, `CoreGraphics`, `SQLite3`) and pure Swift algorithms.

## Conceptual Inspiration

### Core Knowledge Base Paradigm (Inspired by Obsidian)
- **Local-First Plain-Text Vaults**: Notes are stored as standard `.md` files and `.canvas` files in user-selected folders, accessed safely under the macOS App Sandbox via Security-Scoped Bookmarks. Existing `.obsidian/` directories are ignored and left untouched; internal caches live inside the application's sandbox container.
- **Navigation & Workspace Shell**: Left icon ribbon, collapsible Left Sidebar (File Explorer, Full-Text Search, Bookmarks), multi-tab editor workspace, horizontal/vertical split panes, detached preview windows, Quick Switcher (`Cmd+O`), Command Palette (`Cmd+Shift+P`), Back/Forward navigation history, and a collapsible Right Sidebar (Outline, Backlinks with linked/unlinked mentions, Outgoing Links, and YAML Properties inspector).
- **Bidirectional Linking & Structural Markdown**: `[[wikilinks]]` (with aliases, `#headings`, and `^block` targets), `![[embeds]]`, automatic link rewriting on file rename, YAML frontmatter properties, Obsidian-style `> [!callout]` blocks, nested `#tag/subtag` hierarchies, GFM tables, footnotes, and code blocks.
- **Live Preview & Reading Modes**: Hybrid Markdown editing that hides syntax delimiters outside the active cursor line in Live Preview, offers full syntax visibility in Raw Source mode, and renders rich interactive output in Reading View.

### Built-In Plugin Ecosystem Inspiration
Textra integrates the workflows of widely loved community knowledge-base plugins as native, toggleable Swift modules:
1. **Dataview & Bases**: Declarative `TABLE`, `LIST`, and `TASK` queries over YAML frontmatter and inline fields (`key:: value`), plus folder-level table/gallery database views.
2. **Tasks**: Vault-wide task aggregation with due/scheduled/start/done dates, priorities, recurrence rules, and interactive task dashboards.
3. **Calendar & Periodic Notes**: Sidebar mini-calendar with note activity indicators alongside Daily, Weekly, Monthly, Quarterly, and Yearly notes.
4. **Templater**: Dynamic template expansion with date arithmetic, interactive prompts, cursor placement markers, and folder-based auto-application.
5. **Kanban**: Visual drag-and-drop boards backed directly by human-readable Markdown checklists and headings.
6. **Outliner, Advanced Tables & QuickAdd**: Structural list dragging/hoisting, grid-based table editing with `SUM`/`AVG` formulas, and global quick capture.
7. **Omnisearch, Iconize, Folder Notes & Style Settings**: Ranked fuzzy search, custom SF Symbol/emoji icons on files and folders, folder-index notes, and visual theme/typography customization.
8. **Freehand Drawing (Excalidraw-inspired) & Spaced Repetition**: Native vector/freehand sketchpad embeddable in notes and an SM-2 flashcard review engine.
9. **Details Markdown**: Native interactive support for `<details><summary>` collapsible HTML disclosure blocks across Live Preview, Simplified WYSIWYG, and Reading View.

## Original Textra Innovations
- **Dual Editing Modes**:
  - **Standard Mode**: Live Preview + Raw Source + Reading View.
  - **Simplified Mode (WYSIWYG)**: A pure syntax-free block and rich-text editing environment controlled via formatting toolbars, visual pickers, and `/` slash commands, cleanly serializing to standard Markdown.
- **Synchronized Split & Detached Preview Windows**: Live-updating Reading View either beside the editor or in an independent macOS window.
- **Optional Textra Extended Syntax**: Colored highlights (`==color:text==`), superscript/subscript (`^sup^` / `~sub~`), `<kbd>` keycaps, multi-column blocks (`:::columns`), tabbed sections (`:::tabs`), progress bars (`[progress:]`), and status badges (`[badge:]`) — clearly flagged during onboarding as non-standard and toggleable individually or globally.
- **Liquid Glass with Blur Fallback**: Native macOS 26 `.glassEffect` surfaces with automatic `.ultraThinMaterial` blur fallback on macOS 15+ and a user preference toggle.
