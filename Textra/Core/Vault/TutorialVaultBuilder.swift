//
//  TutorialVaultBuilder.swift
//  Textra
//
//  Generates a categorized, multi-folder interactive Tutorial Vault explaining
//  Textra usage, basic Markdown syntax, custom tags/widgets, visual boards,
//  and built-in productivity plugins.
//

import Foundation

public enum TutorialVaultBuilder {

    /// Resolves the target vault directory for a user-picked folder.
    /// If the selected directory does not exist yet or contains no visible items, uses it directly.
    /// Otherwise creates a unique `Textra Tutorial` subfolder so existing folders are never cluttered.
    public static func resolveTargetDirectory(selectedURL: URL, fileManager: FileManager = .default) throws -> URL {
        var isDirectory: ObjCBool = false
        let exists = fileManager.fileExists(atPath: selectedURL.path, isDirectory: &isDirectory)
        if !exists {
            return selectedURL
        }

        if isDirectory.boolValue {
            let visibleItems = try fileManager.contentsOfDirectory(
                at: selectedURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            )
            if visibleItems.isEmpty {
                return selectedURL
            }
        }

        let baseName = "Textra Tutorial"
        let firstCandidate = selectedURL.appendingPathComponent(baseName, isDirectory: true)
        if !fileManager.fileExists(atPath: firstCandidate.path) {
            return firstCandidate
        }

        var suffix = 2
        while true {
            let candidate = selectedURL.appendingPathComponent("\(baseName) \(suffix)", isDirectory: true)
            if !fileManager.fileExists(atPath: candidate.path) {
                return candidate
            }
            suffix += 1
        }
    }

    /// Populates `rootURL` with categorized tutorial folders and notes (folders = categories, files = subcategories).
    /// Existing files are preserved and never overwritten.
    public static func populateTutorialVault(at rootURL: URL, fileManager: FileManager = .default) throws {
        try fileManager.createDirectory(at: rootURL, withIntermediateDirectories: true)

        let folders = [
            "01 - App Basics",
            "02 - Basic Markdown",
            "03 - Custom Textra Tags",
            "04 - Visual Boards",
            "05 - Productivity Plugins",
            "Templates"
        ]
        for folder in folders {
            let folderURL = rootURL.appendingPathComponent(folder, isDirectory: true)
            try fileManager.createDirectory(at: folderURL, withIntermediateDirectories: true)
        }

        for (relativePath, content) in markdownNotes() {
            let fileURL = rootURL.appendingPathComponent(relativePath)
            if !fileManager.fileExists(atPath: fileURL.path) {
                try content.write(to: fileURL, atomically: true, encoding: .utf8)
            }
        }

        let canvasURL = rootURL.appendingPathComponent("04 - Visual Boards/Tutorial Board.canvas")
        if !fileManager.fileExists(atPath: canvasURL.path) {
            try buildTutorialCanvas().write(to: canvasURL, atomically: true, encoding: .utf8)
        }

        let sketchURL = rootURL.appendingPathComponent("04 - Visual Boards/Quick Sketch.textrasketch")
        if !fileManager.fileExists(atPath: sketchURL.path) {
            try buildTutorialSketch().write(to: sketchURL, atomically: true, encoding: .utf8)
        }
    }

    // MARK: - Tutorial Notes

    private static func markdownNotes() -> [(String, String)] {
        [
            ("00 - Start Here.md", startHereNote),
            ("01 - App Basics/Editing Modes.md", editingModesNote),
            ("01 - App Basics/Navigation & Search.md", navigationSearchNote),
            ("01 - App Basics/Workspace & Shortcuts.md", workspaceShortcutsNote),
            ("02 - Basic Markdown/Headings & Text Formatting.md", headingsFormattingNote),
            ("02 - Basic Markdown/Lists, Tasks & Outliner.md", listsTasksOutlinerNote),
            ("02 - Basic Markdown/Links, Media & Footnotes.md", linksMediaFootnotesNote),
            ("02 - Basic Markdown/Tables, Code & Formulas.md", tablesCodeFormulasNote),
            ("03 - Custom Textra Tags/Highlights, Typography & Keycaps.md", highlightsKeycapsNote),
            ("03 - Custom Textra Tags/Callouts & Collapsible Details.md", calloutsDetailsNote),
            ("03 - Custom Textra Tags/Columns, Tabs & Widgets.md", columnsTabsWidgetsNote),
            ("03 - Custom Textra Tags/Math & Diagrams.md", mathDiagramsNote),
            ("04 - Visual Boards/Visual Tools Guide.md", visualToolsGuideNote),
            ("05 - Productivity Plugins/Kanban & Tasks.md", kanbanTasksNote),
            ("05 - Productivity Plugins/Tutorial Kanban.md", tutorialKanbanBoard),
            ("05 - Productivity Plugins/Dataview & Bases.md", dataviewBasesNote),
            ("05 - Productivity Plugins/Flashcards (SM-2).md", flashcardsNote),
            ("05 - Productivity Plugins/Templates & Daily Notes.md", templatesDailyNotesNote),
            ("Templates/Meeting Note.md", meetingTemplateNote)
        ]
    }

    private static let startHereNote = """
    ---
    tags: [tutorial, guide]
    aliases: [Start Here, Tutorial Home]
    status: active
    priority: high
    ---

    # Welcome to the Textra Tutorial

    Each **folder** in the left sidebar is a learning category, and each **file** inside covers one focused topic with live, editable examples.

    > [!tip] How to Use This Tutorial
    > Try editing notes directly right here! Switch between **Live Preview** (<kbd>Cmd+1</kbd>), **Raw Source** (<kbd>Cmd+2</kbd>), **Reading** (<kbd>Cmd+3</kbd>), and syntax-free **Simplified WYSIWYG** (<kbd>Cmd+4</kbd>) in the editor header to see both the underlying syntax and the final output.

    ## Tutorial Categories

    ### 01 — App Basics
    - [[Editing Modes]] — Live Preview, Raw Source, Reading, Simplified WYSIWYG, Split & Detached Preview.
    - [[Navigation & Search]] — Quick Switcher, Command Palette, full-text FTS5 search, OCR in images/PDFs, Multi-Vault switcher.
    - [[Workspace & Shortcuts]] — Sidebars, Inspector, File Recovery, Themes, Liquid Glass, keyboard cheat sheet.

    ### 02 — Basic Markdown
    - [[Headings & Text Formatting]] — Headings, emphasis, strikethrough, inline code, blockquotes, escaping.
    - [[Lists, Tasks & Outliner]] — Nested lists, task checkboxes with priority/dates, Outliner mode.
    - [[Links, Media & Footnotes]] — Wikilinks, embeds, nested tags, images, PDFs, footnotes.
    - [[Tables, Code & Formulas]] — Markdown tables, live `=SUM(...)` / `=AVG(...)` formulas, code blocks, YAML properties.

    ### 03 — Custom Textra Tags
    - [[Highlights, Typography & Keycaps]] — Colored highlights, `^sup^`, `~sub~`, `<kbd>...</kbd>`.
    - [[Callouts & Collapsible Details]] — Callout banners and interactive `<details>` sections.
    - [[Columns, Tabs & Widgets]] — Side-by-side columns, tabs, progress bars, badges.
    - [[Math & Diagrams]] — Native LaTeX math and Mermaid flowcharts.

    ### 04 — Visual Boards
    - [[Visual Tools Guide]] — How to use JSON Canvas, Freehand Sketch, and Knowledge Graph.
    - [[Tutorial Board]] — Open the interactive JSON Canvas board.
    - [[Quick Sketch]] — Open the freehand vector sketchpad.

    ### 05 — Productivity Plugins
    - [[Kanban & Tasks]] — Kanban boards and the global Tasks Dashboard.
    - [[Tutorial Kanban]] — Drag-and-drop sample Kanban board.
    - [[Dataview & Bases]] — Live `dataview` queries, inline fields, and Bases database view.
    - [[Flashcards (SM-2)]] — Spaced repetition flashcards (`::`, `:::`, `?`).
    - [[Templates & Daily Notes]] — Daily Notes, QuickAdd, Templater, and Folder Auto-Template Rules.

    ## Learning Checklist
    - [x] Create your Tutorial Vault
    - [ ] Try switching between **Standard** and **Simplified** editing modes
    - [ ] Explore [[Highlights, Typography & Keycaps]] in **Raw Source** vs **Reading**
    - [ ] Open [[Tutorial Board]] and try Connect mode + `Cmd+Z`
    - [ ] Review a card in the **Flashcards** panel from the left ribbon
    """

    private static let editingModesNote = """
    ---
    tags: [tutorial, basics]
    status: active
    ---

    # Editing Modes

    Back to [[00 - Start Here|Start Here]].

    Textra gives you two ways to write every note — switch anytime from the top editor header or with keyboard shortcuts:

    :::tabs
    :::tab Standard Mode
    Designed for Markdown power users with 3 views:
    - **Live Preview** (<kbd>Cmd+1</kbd>): Hides raw syntax markers on inactive lines while letting you edit Markdown directly.
    - **Raw Source** (<kbd>Cmd+2</kbd>): Shows all syntax tokens and highlights every construct clearly.
    - **Reading** (<kbd>Cmd+3</kbd>): Pure, distraction-free rendered view with interactive checkboxes, tabs, and `<details>`.
    :::tab Simplified Mode
    Designed for zero-syntax visual writing (<kbd>Cmd+4</kbd>):
    - Use the formatting toolbar (`B`, `I`, Code, Link, Heading) or type `/` anywhere in a paragraph for the slash command menu.
    - Literal punctuation (like `*` or `#`) is automatically escaped on save so formatting never breaks unexpectedly.
    :::

    ## Split & Multi-Window Previews

    - **Split Preview** (<kbd>Cmd+\\</kbd>): Opens a side-by-side live Reading pane next to your editor.
    - **Secondary Preview Window** (<kbd>Cmd+Opt+P</kbd>): Pops out a floating window that follows your active note (or stays pinned to one reference note, canvas, sketch, or PDF).

    > [!note] Try It Right Now
    > Press <kbd>Cmd+2</kbd> to see the `:::tabs` markup above, then press <kbd>Cmd+3</kbd> or <kbd>Cmd+4</kbd> to see how Textra renders and edits it visually.
    """

    private static let navigationSearchNote = """
    ---
    tags: [tutorial, basics]
    status: active
    ---

    # Navigation & Search

    Back to [[00 - Start Here|Start Here]].

    ## Fast Navigation
    - **Quick Switcher** (<kbd>Cmd+O</kbd>): Fuzzy-find and jump to any note, canvas, sketch, or media file in milliseconds.
    - **Command Palette** (<kbd>Cmd+P</kbd>): Trigger any Textra command, mode switch, plugin view, or setting.
    - **History** (<kbd>Cmd+[</kbd> / <kbd>Cmd+]</kbd>): Step backward and forward across recently visited notes.
    - **Tabs & Horizontal Scroll**: Middle-click or click notes to open tabs; scroll the top tab bar smoothly when many notes are open.

    ## Full-Text Search & OCR
    Open the **Search** tab in the left sidebar (or press <kbd>Cmd+Shift+F</kbd> for Search & Replace):
    - **FTS5 Full-Text Index**: Ranked BM25 search across titles, tags, frontmatter, and bodies.
    - **Media OCR Toggle** (`text.viewfinder` button in Search): Indexes text inside PNG/JPEG/HEIC images and PDF documents on-device using Apple Vision & PDFKit. Searching finds both direct **OCR** files and **Embed OCR** matches inside notes.
    - **Vault Replace**: Expand the Replace bar to rename terms across the active note or the entire vault.

    ## Multi-Vault Switcher
    1. Open **Settings → General** (or click the vault pill at the bottom status bar) to add another local folder (**Add Another Source**).
    2. Switch between multiple connected vaults directly from the scrollable vault strip in the bottom status bar without restarting Textra.
    """

    private static let workspaceShortcutsNote = """
    ---
    tags: [tutorial, basics]
    status: active
    ---

    # Workspace & Shortcuts

    Back to [[00 - Start Here|Start Here]].

    ## Left Ribbon & Sidebar
    The left ribbon switches between your core tools:
    - **Explorer**: Folder tree, drag-and-drop note/folder moving, Iconize custom folder icons, and Folder Notes.
    - **Search**: Vault-wide search, OCR toggle, and replace.
    - **Tags**: Hierarchical nested tag browser (`#parent/child`).
    - **Bookmarks**: Pinned notes for instant access.
    - **Calendar & Plugins**: Daily Notes calendar, Knowledge Graph, Tasks Dashboard, Bases, Flashcards.

    ## Right Inspector
    The right sidebar adapts to what you are viewing:
    - For Markdown notes: **Outline** (clickable heading tree), **Backlinks** (linked + unlinked mentions), **Outgoing Links**, **Graph** (local graph), and **Properties** (YAML frontmatter editor).
    - For Canvas, Sketch, Images, and PDFs: automatically focuses on **Backlinks**, **Outgoing Links**, and **Local Graph**.

    ## Safety, Themes & Liquid Glass
    - **File Recovery**: Automatic local snapshots let you inspect and restore earlier versions of any note.
    - **Themes & Accent**: Switch presets (`Obsidian Dark`, `Warm Paper`, `Midnight Ink`, `System`) or toggle macOS System Accent in **Settings → Appearance** with adaptive macOS Liquid Glass controls.

    <details>
    <summary>Essential Keyboard Shortcuts</summary>

    | Action | Shortcut |
    | :--- | :--- |
    | New Note | <kbd>Cmd+N</kbd> |
    | New Canvas | <kbd>Cmd+Shift+C</kbd> |
    | New Sketch | <kbd>Cmd+Shift+K</kbd> |
    | New Kanban Board | <kbd>Cmd+Opt+K</kbd> |
    | Quick Switcher | <kbd>Cmd+O</kbd> |
    | Command Palette | <kbd>Cmd+P</kbd> |
    | Global Knowledge Graph | <kbd>Cmd+G</kbd> |
    | Save Immediately | <kbd>Cmd+S</kbd> |
    | Undo / Redo (Notes, Canvas, Sketch) | <kbd>Cmd+Z</kbd> / <kbd>Cmd+Shift+Z</kbd> |

    </details>
    """

    private static let headingsFormattingNote = """
    ---
    tags: [tutorial, markdown]
    status: active
    ---

    # Headings & Text Formatting

    Back to [[00 - Start Here|Start Here]].

    ## Headings
    Start a line with `1` to `6` `#` symbols followed by a space (`# H1` through `###### H6`). Headings populate the right-hand **Outline** inspector and can be linked directly with `[[Note#Heading]]`.

    ## Inline Emphasis & Code
    | Style | Syntax | Result |
    | :--- | :--- | :--- |
    | Bold | `**bold**` | **bold** |
    | Italic | `*italic*` | *italic* |
    | Bold + Italic | `***both***` | ***both*** |
    | Strikethrough | `~~old~~` | ~~old~~ |
    | Inline Code | `` `let x = 1` `` | `let x = 1` |

    ## Blockquotes & Dividers
    Prefix lines with `>` to create a blockquote:

    > "Simplicity is prerequisite for reliability." — Edsger W. Dijkstra

    Use three hyphens `---` on its own line for a horizontal divider:

    ---

    ## Literal Punctuation (Backslash Escapes)
    Need a literal asterisk or hash without formatting? Prefix it with `\\`:
    `\\*not italic\\*` renders as \\*not italic\\*. In **Simplified Mode**, Textra adds escapes automatically when needed.
    """

    private static let listsTasksOutlinerNote = """
    ---
    tags: [tutorial, markdown]
    status: active
    ---

    # Lists, Tasks & Outliner

    Back to [[00 - Start Here|Start Here]].

    ## Unordered & Ordered Lists
    Indent sub-items with 2 or 4 spaces:

    - Top-level bullet (`-`, `*`, or `+`)
      - Nested sub-item
        - Deeply nested detail
    1. First ordered step
    2. Second ordered step

    ## Interactive Tasks
    Create clickable checkboxes with `- [ ]` (incomplete) and `- [x]` (done). Textra also recognizes optional priority markers (`⏫` high, `🔼` medium, `🔽` low) and due dates (`📅 YYYY-MM-DD`):

    - [x] Read the Lists & Tasks tutorial
    - [ ] Try clicking a checkbox directly in Live Preview or Reading view 🔼 📅 2026-12-05
    - [ ] Open the Tasks Dashboard (<kbd>Cmd+Shift+T</kbd>) to filter all tasks across the vault ⏫ 📅 2026-12-10

    ## Outliner Mode
    Click the **Outliner** toggle button in the editor header (or Command Palette → `Toggle Outliner Mode`) when working on hierarchical lists:
    - Focus/zoom into any bullet branch
    - Reorder siblings up/down and indent/outdent cleanly
    - Toggle any bullet into a task checkbox with one click
    """

    private static let linksMediaFootnotesNote = """
    ---
    tags: [tutorial, markdown]
    status: active
    ---

    # Links, Media & Footnotes

    Back to [[00 - Start Here|Start Here]].

    ## Wikilinks & Note Embeds
    - Standard link: `[[Editing Modes]]` → [[Editing Modes]]
    - Custom display text (alias): `[[00 - Start Here|Tutorial Home]]` → [[00 - Start Here|Tutorial Home]]
    - Heading anchor: `[[Editing Modes#Split & Multi-Window Previews]]`
    - Embed another note inline: `![[Templates & Daily Notes]]`
    - Standard Markdown external link: `[JSON Canvas Spec](https://jsoncanvas.org)` → [JSON Canvas Spec](https://jsoncanvas.org)

    > [!tip] Safe Renaming
    > When you rename a note in the left Explorer, Textra automatically updates all `[[wikilinks]]` pointing to it across your vault.

    ## Images & PDFs
    Drop or save images and PDFs inside your vault and reference them either with Obsidian embeds or standard Markdown:
    - Obsidian image embed with optional width: `![[diagram.png|420]]` or `![[diagram.png|420x260]]`
    - Standard Markdown image: `![Alt text](./assets/chart.png)`
    - PDF link with page target: `[[manual.pdf#page=3]]`
    - Opening an image or PDF directly shows zoom/fit controls or the native PDF viewer; if an image path goes missing, Textra preserves its last known dimensions with a clean placeholder frame.

    ## Nested Tags & Footnotes
    Organize topics hierarchically anywhere in body text or YAML frontmatter using slashes, such as `#tutorial/markdown` or `#projects/active/textra`.

    Add academic or reference footnotes with `[^1]`[^1] and define them anywhere in the note:

    [^1]: Footnotes automatically jump back and forth between the inline marker and the note footer.
    """

    private static let tablesCodeFormulasNote = """
    ---
    tags: [tutorial, markdown]
    status: active
    ---

    # Tables, Code & Formulas

    Back to [[00 - Start Here|Start Here]].

    ## Markdown Tables & Live Formulas
    Textra supports standard GFM alignment (`:---`, `:---:`, `---:`) **plus** live spreadsheet formulas inside table cells (`=SUM(above)`, `=AVG(above)`, `=COUNT(above)`, `=SUM(B2:B4)`):

    | Expense Category | Monthly Cost | Share |
    | :--- | ---: | ---: |
    | Hosting | 12 | 40% |
    | Backups | 8 | 27% |
    | Domain | 10 | 33% |
    | **Total** | =SUM(above) | — |
    | **Average** | =AVG(B2:B4) | — |

    ## Advanced Table Editor
    Place your cursor inside a table and click the **Table Editor** icon in the editor header (it highlights whenever your cursor is inside a table) to add/remove rows, reorder columns, change alignment, and evaluate formulas visually.

    ## Fenced Code Blocks & Properties
    Use triple backticks with a language tag:

    ```swift
    struct NoteSummary {
        let title: String
        let wordCount: Int
    }
    ```

    At the top of any Markdown file, YAML frontmatter between `---` lines stores structured metadata (`tags`, `aliases`, `status`, custom fields) editable both as text and in the right-hand **Properties** inspector.
    """

    private static let highlightsKeycapsNote = """
    ---
    tags: [tutorial, syntax]
    status: active
    ---

    # Highlights, Typography & Keycaps

    Back to [[00 - Start Here|Start Here]].

    > [!warning] Optional & Portable
    > All custom Textra tags in this category can be toggled individually or disabled altogether in **Settings → Syntax Extensions** if you need 100% strict CommonMark portability.

    ## Colored Highlights (`==...==`)
    Wrap text in `==...==` for a classic highlight, or add a color prefix (`green`, `blue`, `pink`, `orange`, `purple`, `red`, `teal`):

    - Default: ==important idea== (`==important idea==`)
    - Green: ==green:completed step== (`==green:completed step==`)
    - Blue: ==blue:reference note== (`==blue:reference note==`)
    - Pink: ==pink:creative spark== (`==pink:creative spark==`)
    - Orange: ==orange:needs review== (`==orange:needs review==`)
    - Purple: ==purple:concept== (`==purple:concept==`)
    - Red: ==red:critical blocker== (`==red:critical blocker==`)
    - Teal: ==teal:tip== (`==teal:tip==`)

    ## Superscript, Subscript & Keycaps
    - Superscript (`^...^`): E = mc^2^, footnote 10^th^
    - Subscript (`~...~`): H~2~O, CO~2~
    - Keyboard shortcuts (`<kbd>...</kbd>`): Press <kbd>Cmd+K</kbd> or <kbd>Cmd+Shift+P</kbd>
    """

    private static let calloutsDetailsNote = """
    ---
    tags: [tutorial, syntax]
    status: active
    ---

    # Callouts & Collapsible Details

    Back to [[00 - Start Here|Start Here]].

    ## Obsidian-Style Callouts
    Begin a blockquote with `> [!type] Optional Title`:

    > [!note] Informational Note
    > Useful for definitions and neutral context.

    > [!tip] Pro Tip
    > Combine callouts with wikilinks like [[Columns, Tabs & Widgets]].

    > [!warning] Heads Up
    > Double-check your formula cell ranges after deleting rows.

    > [!danger] Destructive Action
    > Built-in File Recovery keeps snapshots even after big edits.

    > [!example] Supported Callout Types
    > `note`, `info`, `tip`, `warning`, `danger`, `example`, `quote`

    ## Collapsible `<details>` Sections
    Keep long checklists, code snippets, or answers neatly folded until clicked:

    ```markdown
    <details>
    <summary>Click to expand hidden solution</summary>

    Inside `<details>`, you can write full Markdown lists, links, and code.

    </details>
    ```

    Live preview:

    <details>
    <summary>Click to expand hidden solution</summary>

    Inside `<details>`, you can write full Markdown lists, `[[wikilinks]]`, and formatted text!

    </details>
    """

    private static let columnsTabsWidgetsNote = """
    ---
    tags: [tutorial, syntax]
    status: active
    ---

    # Columns, Tabs & Widgets

    Back to [[00 - Start Here|Start Here]].

    ## Side-by-Side Columns (`:::columns`)
    Separate columns using `---` inside a `:::columns` ... `:::` block:

    :::columns
    ### Pros
    - Clean side-by-side comparison
    - Full Markdown inside every column
    - Works in Simplified WYSIWYG too
    ---
    ### Best Uses
    - Pros vs. Cons lists
    - Bilingual notes
    - Before / After summaries
    :::

    ## Interactive Tabs (`:::tabs`)
    Group alternatives cleanly inside `:::tabs` and `:::tab Title`:

    :::tabs
    :::tab Swift Example
    ```swift
    print("Hello from Textra Tabs!")
    ```
    :::tab JSON Canvas
    Use `.canvas` files for spatial brainstorming and architecture maps.
    :::tab Checklist
    - [x] Create tabbed section
    - [ ] Click between tabs in Reading mode
    :::

    ## Progress Bars & Status Badges
    Track milestones inline with `[progress: Label | Percent%]` and `[badge:color:Text]`:

    [progress: Tutorial Progress | 65%]

    [badge:green:Ready] [badge:blue:v1.0] [badge:orange:In Review] [badge:purple:Native SwiftUI]
    """

    private static let mathDiagramsNote = """
    ---
    tags: [tutorial, syntax, math]
    status: active
    ---

    # Math & Diagrams

    Back to [[00 - Start Here|Start Here]].

    ## LaTeX Math Expressions
    Textra renders inline and block math natively without an internet connection:

    - Inline math uses single dollar signs `$...$`: Euler's identity $e^{i\\pi} + 1 = 0$ and energy $E = mc^2$.
    - Block equations use double dollar signs `$$`:

    $$
    x = \\frac{-b \\pm \\sqrt{b^2 - 4ac}}{2a}
    $$

    ## Native Mermaid Diagrams
    Write a fenced code block marked ```` ```mermaid ```` to render flowcharts directly inside your note:

    ```mermaid
    flowchart LR
        A[Capture Thought] --> B[Link with Wikilinks]
        B --> C[Visualize on Canvas]
        B --> D[Review Flashcards]
    ```
    """

    private static let visualToolsGuideNote = """
    ---
    tags: [tutorial, visual]
    status: active
    ---

    # Visual Tools Guide

    Back to [[00 - Start Here|Start Here]].

    Textra includes three native visual workspaces right alongside your Markdown notes:

    ## 1. JSON Canvas (`*.canvas`)
    Open [[Tutorial Board]] to try the infinite 2D board compatible with the open **JSON Canvas 1.0** format:
    - **Create**: Add Text Cards, File Cards (linked to any vault note), Link Cards, or Groups from the top toolbar.
    - **Move & Resize**: Drag cards smoothly or pull any corner/edge resize handle.
    - **Connect Cards**: Activate the **Connect** toggle in the Canvas toolbar, then click anywhere on the source card and click anywhere on the target card to draw a directed arrow. While Connect is active, card text editing stays locked so every click registers cleanly.
    - **Undo / Redo**: Use the toolbar buttons or press <kbd>Cmd+Z</kbd> / <kbd>Cmd+Shift+Z</kbd>.

    ## 2. Freehand Sketch (`*.textrasketch`)
    Open [[Quick Sketch]] to draw vector diagrams and hand-sketched layouts:
    - **Tools**: Select, Pen, Rectangle, Ellipse, Diamond, Line, Arrow, Text, Eraser.
    - **Stroke & Arrowheads**: Adjusting line thickness scales both line strokes and arrowheads proportionally.
    - **Undo / Redo**: Full <kbd>Cmd+Z</kbd> / <kbd>Cmd+Shift+Z</kbd> support.

    ## 3. Knowledge Graph (<kbd>Cmd+G</kbd>)
    - **Global Graph**: Explore clusters of notes, orphaned pages, and tag connections across your entire vault.
    - **Local Graph**: Open the **Graph** tab in the right Inspector to see immediate neighbors of the note you are currently reading.
    """

    private static let kanbanTasksNote = """
    ---
    tags: [tutorial, plugins]
    status: active
    ---

    # Kanban & Tasks

    Back to [[00 - Start Here|Start Here]].

    ## Kanban Boards (`kanban-plugin: board`)
    Any standard Markdown file whose YAML frontmatter contains:

    ```yaml
    ---
    kanban-plugin: board
    ---
    ```

    automatically renders as an interactive drag-and-drop **Kanban Board**, where each `## Heading` becomes a column and each `- [ ]` task becomes a card!
    Open [[Tutorial Kanban]] to test dragging cards between columns, or create a new board anytime with <kbd>Cmd+Opt+K</kbd>.

    ## Tasks Dashboard (<kbd>Cmd+Shift+T</kbd>)
    Textra scans every `- [ ]` and `- [x]` checkbox across your entire vault so you can filter by **All**, **Today**, **Overdue**, **High Priority**, or **Done**, and check items off from one unified dashboard:

    - [ ] Filter tasks by priority in Tasks Dashboard ⏫ 📅 2026-12-03
    - [ ] Drag a card on [[Tutorial Kanban]] 🔼
    - [x] Learn how Kanban Markdown storage works
    """

    private static let tutorialKanbanBoard = """
    ---
    kanban-plugin: board
    ---

    ## To Learn

    - [ ] Try Simplified WYSIWYG mode (`Cmd+4`)
    - [ ] Test OCR search on an image or PDF
    - [ ] Connect two cards on [[Tutorial Board]]

    ## Practicing

    - [ ] Create a custom Folder Auto-Template rule
    - [ ] Link notes using `[[wikilinks]]` and check Backlinks

    ## Mastered

    - [x] Set up the Textra Tutorial Vault
    """

    private static let dataviewBasesNote = """
    ---
    tags: [tutorial, plugins]
    status: active
    priority: medium
    owner: You
    ---

    # Dataview & Bases

    Back to [[00 - Start Here|Start Here]].

    ## Inline Fields & Frontmatter
    In addition to YAML frontmatter at the top of a file, Textra indexes inline `key:: value` metadata anywhere in a note:

    project:: Textra Tutorial
    stage:: interactive-guide

    ## Live Dataview Queries
    Write a ```` ```dataview ```` code block (`TABLE`, `LIST`, or `TASK`) to query your notes dynamically. Here is a live query pulling tutorial notes tagged `#tutorial`:

    ```dataview
    TABLE status, priority
    FROM #tutorial
    ```

    ## Bases Database View (<kbd>Cmd+Shift+B</kbd>)
    Open **Bases** from the left ribbon or Command Palette to browse, sort, and filter notes in a structured spreadsheet-like view powered by their frontmatter properties.
    """

    private static let flashcardsNote = """
    ---
    tags: [flashcards, tutorial]
    status: active
    ---

    # Flashcards (SM-2 Spaced Repetition)

    Back to [[00 - Start Here|Start Here]].

    Add `#flashcards` anywhere in a note (or in its frontmatter) and Textra will index its cards for **SuperMemo SM-2** spaced repetition review. Open **Flashcards** (<kbd>Cmd+Shift+J</kbd>) from the left ribbon to study the cards below!

    ## Three Flashcard Formats
    1. **One-way inline (`::`)**: `Question :: Answer`
    2. **Bidirectional inline (`:::`)**: `Term ::: Definition` (reviews both directions)
    3. **Multi-line (`?` on its own line)**: Question above `?`, multi-line answer below.

    ## Practice Cards
    What shortcut opens the Quick Switcher anywhere in Textra? :: Cmd+O
    What frontmatter property turns any Markdown note into a Kanban board? :: kanban-plugin: board
    Simplified Mode ::: Syntax-free WYSIWYG editor that automatically escapes literal Markdown characters on save
    How do you create a green highlight using Textra extended syntax?
    ?
    Wrap the text like this: `==green:your text==`
    """

    private static let templatesDailyNotesNote = """
    ---
    tags: [tutorial, plugins]
    status: active
    ---

    # Templates & Daily Notes

    Back to [[00 - Start Here|Start Here]].

    ## Daily Notes (<kbd>Cmd+Shift+D</kbd>)
    Click the Calendar icon in the left ribbon (or press <kbd>Cmd+Shift+D</kbd>) to jump straight to today's note inside your configured Daily Notes folder. The Calendar sidebar highlights every date that already has a note.

    ## QuickAdd (<kbd>Cmd+Shift+N</kbd>)
    Capture a fast thought, task, or timestamped log directly into a target note or inbox without losing your current place.

    ## Templater (<kbd>Cmd+Shift+E</kbd>)
    Store reusable templates inside your `Templates/` folder using dynamic placeholders:
    - `<% tp.date.now("yyyy-MM-dd") %>` — current date
    - `<% tp.file.title %>` — new note title
    - `<% tp.system.prompt("Label", "Default") %>` — interactive input dialog
    - `<% tp.file.cursor() %>` — initial cursor placement

    Look inside [[Meeting Note]] in the `Templates/` folder to see a working template.

    ## Folder Auto-Template Rules
    In **Settings → Templates & Daily**, pair any vault folder with a template file (for example, `Meetings` → `Templates/Meeting Note.md`). Whenever you create a new note inside that folder, Textra applies the chosen template automatically!
    """

    private static let meetingTemplateNote = """
    ---
    date: <% tp.date.now("yyyy-MM-dd") %>
    attendees: <% tp.system.prompt("Attendees", "Team") %>
    tags: [meeting]
    ---

    # <% tp.file.title %>

    ## Agenda
    - <% tp.file.cursor() %>

    ## Notes & Decisions
    - 

    ## Action Items
    - [ ] 
    """

    // MARK: - Visual Sample Files

    private static func buildTutorialCanvas() -> String {
        let group = JSONCanvasNode(
            id: "tutorial-group",
            type: .group,
            x: -360,
            y: -170,
            width: 820,
            height: 370,
            color: "4",
            label: "Textra Tutorial Board"
        )
        let startFile = JSONCanvasNode(
            id: "start-file",
            type: .file,
            x: -320,
            y: -90,
            width: 240,
            height: 150,
            color: "5",
            file: "00 - Start Here.md"
        )
        let tipsCard = JSONCanvasNode(
            id: "tips-card",
            type: .text,
            x: -10,
            y: -100,
            width: 270,
            height: 170,
            color: "2",
            text: "## Canvas Tips\n\n- Drag corners to resize smoothly\n- Toggle **Connect** and click anywhere on two cards to link them\n- Press **Cmd+Z** to undo changes"
        )
        let nextCard = JSONCanvasNode(
            id: "next-card",
            type: .text,
            x: 310,
            y: -70,
            width: 140,
            height: 110,
            color: "6",
            text: "Try adding a new card or dragging this one!"
        )
        let edge1 = JSONCanvasEdge(
            id: "edge-start-tips",
            fromNode: "start-file",
            fromSide: .right,
            toNode: "tips-card",
            toSide: .left,
            toEnd: .arrow,
            label: "learn"
        )
        let edge2 = JSONCanvasEdge(
            id: "edge-tips-next",
            fromNode: "tips-card",
            fromSide: .right,
            toNode: "next-card",
            toSide: .left,
            toEnd: .arrow,
            label: "try it"
        )
        return JSONCanvasCodec.encode(
            JSONCanvasDocument(nodes: [group, startFile, tipsCard, nextCard], edges: [edge1, edge2])
        )
    }

    private static func buildTutorialSketch() -> String {
        let box1 = SketchElement(
            kind: .rectangle,
            x: 80,
            y: 120,
            width: 170,
            height: 80,
            strokeColor: "accent",
            fillColor: "accent",
            strokeWidth: 2.5
        )
        let boxLabel = SketchElement(
            kind: .text,
            x: 110,
            y: 148,
            width: 120,
            height: 28,
            text: "Idea Box",
            strokeColor: "accent",
            strokeWidth: 2.0
        )
        let arrow = SketchElement(
            kind: .arrow,
            x: 265,
            y: 160,
            width: 110,
            height: 0,
            strokeColor: "orange",
            strokeWidth: 3.5
        )
        let circle = SketchElement(
            kind: .ellipse,
            x: 390,
            y: 115,
            width: 140,
            height: 90,
            strokeColor: "green",
            fillColor: "green",
            strokeWidth: 2.5
        )
        let circleLabel = SketchElement(
            kind: .text,
            x: 422,
            y: 148,
            width: 90,
            height: 28,
            text: "Sketch!",
            strokeColor: "green",
            strokeWidth: 2.0
        )
        return SketchCodec.encode(
            SketchDocument(elements: [box1, boxLabel, arrow, circle, circleLabel])
        )
    }
}
