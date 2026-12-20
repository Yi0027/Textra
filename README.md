# Textra

> **📌 Installation:** Available via [Homebrew](#option-1-homebrew-recommended) or [direct download](#option-2-direct-download). See [Installation](#-installation) below.  
> **🛠️ Project Status:** Right now the focus is intensive bug-fixing, alongside gradual development and testing of large new features. If you encounter any bugs, please open an issue and I'll gladly fix them!

No big words or corporate fluff here.  
This is just a solid, good-looking Markdown text editor & knowledge base for macOS that I built for myself, because nothing else on the market felt right.

If you've also been looking for a lightweight, local-first notes app that actually handles Markdown, wikilinks, and plain-text vaults properly — maybe this one will click with you.

---

**Jump to:**
- [✨ Features](#-features)
- [⌨️ Keyboard Shortcuts](#️-keyboard-shortcuts)
- [🖼️ Screenshots](#️-screenshots)
- [🔧 Requirements](#-requirements)
- [📦 Installation](#-installation)
- [🙏 Acknowledgements](#-acknowledgements)
- [📄 License](#-license)

---

## ✨ Features

- **Local-First Plain-Text Vaults** — standard `.md` / `.canvas` files in any folder you choose. No lock-in, Obsidian-compatible, App Sandbox safe.
- **Full Markdown Engine** — `[[wikilinks]]`, `![[embeds]]`, callouts, nested tags, YAML properties, LaTeX math, Mermaid diagrams, footnotes, GFM tables.
- **Two Editing Modes** — Live Preview / Raw Source / Reading View, plus a syntax-free WYSIWYG mode with toolbars and `/` commands.
- **Built-In Workflows** — tasks, kanban boards, templates, periodic notes, Dataview queries, SM-2 flashcards, web clipper, markdown linter.
- **On-Device Intelligence** — FTS5 full-text search, semantic related notes, OCR inside images & PDFs, interactive knowledge graph. No cloud, no telemetry.
- **Security & Voice** — AES-256-GCM note encryption, on-device voice dictation.
- **Automation** — embedded MCP server for AI assistants (50+ tools), `textra://` URL scheme, Siri & Shortcuts support.
- **Native macOS UI** — Liquid Glass on macOS 26+ with blur fallback, custom themes, accent colors, and typography.

<details>
<summary><b>📋 Full Feature List</b></summary>

### 📂 Vaults & Files (Local-First)
- **Plain-Text Vaults**: Notes live as standard `.md` and `.canvas` files in any folder you choose — no proprietary database, no lock-in. Access happens safely under the App Sandbox via security-scoped bookmarks.
- **Obsidian-Friendly**: Existing vaults work as-is; `.obsidian/` directories are ignored and left untouched. Internal caches stay inside the app's sandbox container.
- **Live Folder Watcher**: External changes are picked up automatically, with conflict handling and **file recovery snapshots** you can browse and restore.
- **Visibility Rules**: Hide files or folders from the workspace without deleting them.
- **Quick Viewer**: Peek at files in lightweight detached windows without disturbing your workspace.
- **Tutorial Vault**: A built-in interactive vault that demonstrates the features on first launch.

### 📝 Markdown Engine (Pure Swift)
- **CommonMark + GFM**: Tables, task lists, strikethrough, autolinks, footnotes, and code blocks — parsed and serialized by a built-in pure-Swift engine.
- **Bidirectional Linking**: `[[wikilinks]]` with aliases, `#heading` and `^block` targets, `![[embeds]]`, and automatic link rewriting when a file is renamed.
- **Structure & Metadata**: YAML frontmatter properties, Obsidian-style `> [!callout]` blocks, nested `#tag/subtag` hierarchies, and interactive `<details><summary>` disclosure blocks.
- **Math & Diagrams**: LaTeX math rendering and Mermaid diagram support, rendered natively.
- **Optional Extended Syntax**: Colored highlights (`==text==`), superscript/subscript (`^sup^` / `~sub~`), `<kbd>` keycaps, multi-column blocks (`:::columns`), tabbed sections (`:::tabs`), progress bars (`[progress:]`), and status badges (`[badge:]`) — clearly flagged as non-standard and toggleable individually or globally.

### ✏️ Editing Modes
- **Standard Mode**: Live Preview (syntax hidden outside the cursor line), Raw Source, and a rich interactive Reading View.
- **Simplified Mode (WYSIWYG)**: A syntax-free block/rich-text editing environment with formatting toolbars, visual pickers, and `/` slash commands — cleanly serializing back to standard Markdown.
- **Synchronized Previews**: Live-updating Reading View beside the editor, in split panes, or in a detached window.

### 🗂️ Workspace
- **Obsidian-Style Shell**: Left icon ribbon, collapsible left sidebar (file explorer, full-text search, bookmarks), multi-tab editor, horizontal/vertical split panes.
- **Quick Switcher & Command Palette**: Jump to any file or run any command without leaving the keyboard.
- **Navigation History**: Back/forward through your editing trail.
- **Right Inspector**: Outline, backlinks (with linked *and* unlinked mentions), outgoing links, and a YAML properties editor.

### 🔌 Built-In Plugin Workflows (Native Modules)
Widely-loved community-plugin workflows, reimplemented natively and toggleable:

- **Dataview & Bases** — Declarative `TABLE`, `LIST`, and `TASK` queries over YAML frontmatter and inline fields (`key:: value`), plus folder-level table/gallery database views.
- **Tasks** — Vault-wide task aggregation with due/scheduled/start/done dates, priorities, recurrence rules, and interactive dashboards.
- **Calendar & Periodic Notes** — Sidebar mini-calendar with activity indicators; Daily, Weekly, Monthly, Quarterly, and Yearly notes.
- **Templater** — Dynamic template expansion with date arithmetic, interactive prompts, cursor placement markers, and folder-based auto-application.
- **Kanban** — Visual drag-and-drop boards backed directly by human-readable Markdown checklists and headings.
- **Outliner & Advanced Tables** — Structural list dragging/hoisting and a grid-based table editor with `SUM`/`AVG` formulas.
- **QuickAdd** — Global quick capture from anywhere in the app.
- **Omnisearch** — Ranked full-text search on a SQLite FTS5 index, with `tag:`, `path:`, and `prop:` operators.
- **Web Clipper** — Converts web pages (HTML) into clean CommonMark/GFM or Textra Enhanced Markdown.
- **Markdown Linter** — Format and lint the active note on demand.

### 🕸️ Graph & On-Device Intelligence
- **Knowledge Graph**: Global interactive graph of notes and links, plus per-note backlinks.
- **Semantic Related Notes**: On-device semantic similarity (Apple NaturalLanguage embeddings + lemma-based TF-IDF + Accelerate vector math) — find conceptually related notes without exact word matches. No cloud, no telemetry.
- **OCR Index**: On-device Vision OCR and PDFKit text extraction let you search *inside* images and PDF documents in your vault.
- **Spotlight Integration**: Vault content is indexed for macOS system search.

### 🔐 Security
- **Note Encryption**: Encrypt individual notes with **AES-256-GCM + PBKDF2-HMAC-SHA256**. Encrypted notes remain self-describing `.md` files (vendor-lock-free), with an offline WebCrypto-based decryption page for reading them outside the app, and a single shortcut to lock everything.

### 🎙️ Voice Capture
- **Voice Notes & Dictation**: Built-in recorder with on-device transcription (macOS 26+ Speech Analyzer, smart or standard dictation) — capture audio + transcript or transcript only, and insert the result straight into a note.

### 🎨 Canvas, Sketch & Flashcards
- **JSON Canvas**: Full reader/editor for the open `.canvas` format (visual thought-boarding with cards and edges).
- **Freehand Sketch**: A native vector sketchpad (`.textrasketch`) that can be embedded directly in notes.
- **Spaced Repetition**: Built-in SM-2 flashcard engine — create cards from a selection and review them in a dedicated dashboard.

### 📤 Export & Print
- Export notes as **HTML** or **PDF**, and print directly from the app.

### 🔗 Integrations & Automation
- **MCP Server (for AI assistants)**: An embedded, localhost-only (`127.0.0.1`) Streamable HTTP MCP endpoint (`/mcp`, default port `27124`, Bearer-token protected) exposing **50+ tools** — read/write/search notes, run Dataview queries, toggle tasks, edit canvas/kanban/sketches, review flashcards, search OCR text, grep the vault, manage bookmarks and recovery snapshots, and more. Ideal for wiring Textra up to AI coding assistants and agents. Configurable in **Settings → MCP Bridge**.
- **`textra://` URL Scheme**: Open notes, run searches, append to daily notes, or create notes from other apps — with path-traversal protection and a confirmation sheet for write actions.
- **App Intents**: Siri and Shortcuts support for common actions.
- **System Integration**: Native document types for `.md`, `.canvas`, and `.textrasketch` files, plus drag & drop.

### 🖥️ Interface
- **Liquid Glass with Blur Fallback**: Native `.glassEffect` surfaces on macOS 26+, automatic `.ultraThinMaterial` blur fallback on macOS 15+, with a user toggle.
- **Themes & Typography**: Multiple built-in themes (System Adaptive, Obsidian Graphite, Warm Paper, Midnight Ink), accent color customization, and selectable font styles (serif, rounded, monospaced).
- **Localization-Ready**: All UI strings live in a strings catalog (currently English).

</details>

*Platform note: macOS is the only supported platform today. Basic groundwork for iOS/iPadOS and watchOS is laid into the architecture (a platform abstraction layer and scaffolded targets), but those ports are not complete or supported yet.*

---

## ⌨️ Keyboard Shortcuts

<details>
<summary><b>Show all keyboard shortcuts</b></summary>

| Shortcut | Action |
|---|---|
| `Cmd` + `N` | New note |
| `Cmd` + `Shift` + `C` | New canvas |
| `Cmd` + `Shift` + `K` | New sketch |
| `Cmd` + `Option` + `K` | New kanban board |
| `Cmd` + `Shift` + `N` | QuickAdd capture |
| `Cmd` + `Option` + `U` | Clip URL to Markdown |
| `Cmd` + `Shift` + `D` | Open today's daily note |
| `Cmd` + `Option` + `W` / `M` | Open weekly / monthly note |
| `Cmd` + `Shift` + `E` | Insert / apply template |
| `Cmd` + `S` | Save note |
| `Cmd` + `Option` + `Shift` + `E` | Export note as PDF / HTML |
| `Cmd` + `P` | Print |
| `Cmd` + `Shift` + `O` | Open file (Quick Viewer) |
| `Cmd` + `O` | Quick Switcher |
| `Cmd` + `Shift` + `P` | Command Palette |
| `Cmd` + `G` | Global knowledge graph |
| `Cmd` + `Shift` + `T` | Tasks dashboard |
| `Cmd` + `Shift` + `B` | Bases database |
| `Cmd` + `Shift` + `J` | Flashcards (SM-2) |
| `Cmd` + `Option` + `F` | Create flashcard from selection |
| `Cmd` + `Shift` + `F` | Search & replace in vault |
| `Cmd` + `Shift` + `G` | Show nested tags pane |
| `Cmd` + `Option` + `R` | File recovery snapshots |
| `Cmd` + `[` / `Cmd` + `]` | Back / forward navigation |
| `Cmd` + `1` / `2` / `3` | Live Preview / Raw Source / Reading View |
| `Cmd` + `4` | Simplified mode (WYSIWYG) |
| `Cmd` + `Option` + `O` | Toggle outliner mode |
| `Cmd` + `Option` + `T` | Open table editor |
| `Option` + `Shift` + `F` | Format / lint active note |
| `Cmd` + `Option` + `V` | Voice note / dictate |
| `Cmd` + `Option` + `B` | Copy synced block embed |
| `Cmd` + `Option` + `X` | Toggle extended syntax extensions |
| `Cmd` + `Option` + `Shift` + `L` | Lock all encrypted notes |
| `Cmd` + `\` | Toggle live split preview |
| `Cmd` + `Option` + `P` | Open detached preview window |
| `Cmd` + `Shift` + `L` / `R` | Toggle left sidebar / right inspector |

</details>

---

## 🖼️ Screenshots

One and the same note — shown in three different editing modes:

**Reading View** — rendered LaTeX math, Mermaid diagrams, and YAML properties:

![Reading View](screenshots/reading-view.png)

**Raw Source** — the same note as plain Markdown source:

![Raw Source](screenshots/raw-source.png)

**Simplified Mode (WYSIWYG)** — syntax-free block editing with formatting toolbars:

![Simplified WYSIWYG](screenshots/simplified-wysiwyg.png)

---

## 🔧 Requirements

- **macOS 15.0+** — minimum
- **macOS 26.0+** — recommended: enables the Liquid Glass design and on-device smart dictation
- **Xcode 27.2+** (Swift 6 toolchain; uses the modern `project.xcproj` format) if building from source

---

## 📦 Installation

### Option 1: Homebrew (recommended)

The easiest way. Homebrew installs the app and handles the macOS quarantine + ad-hoc signing automatically — no Terminal commands needed after install.

> **Don't have Homebrew yet?**  
> Install it first — it's one command and takes a few minutes:  
> https://brew.sh

To install:

```bash
brew tap yi0027/textra
brew install --cask yi0027/textra/textra
```

To update later:

```bash
brew upgrade --cask yi0027/textra/textra
```

To uninstall:

```bash
brew uninstall --cask textra
brew untap yi0027/textra
```

### Option 2: Direct download

Grab the latest `.dmg` from [Releases](https://github.com/Yi0027/Textra/releases/), open it, and drag `Textra.app` into your `Applications` folder.

Since I didn't pay Apple for a Developer ID (it's expensive and a pain), macOS will show a warning on first launch: *"Textra cannot be opened because the developer cannot be verified."* This is expected — the app is ad-hoc signed, just not notarized by Apple.

**To open it:**

1. Try to open `Textra.app` from your `Applications` folder. You'll see the warning — dismiss it (click **Done** or **Cancel**).
2. Open **System Settings** → **Privacy & Security**.
3. Scroll down to the **Security** section. You'll see a message like *"Textra.app was blocked from use because it is not from an identified developer."*
4. Click **Open Anyway**.
5. Enter your password if prompted, then click **Open** in the final dialog.

You only need to do this once. After that, the app opens normally with a double-click.

> **Note:** The **Open Anyway** button is only available for about an hour after you try to open the app. If you don't see it, try launching `Textra.app` again, then go back to System Settings → Privacy & Security.

---

#### If that doesn't work

On some macOS versions, the **Open Anyway** button doesn't appear reliably. In that case, open **Terminal** and run:

```bash
sudo xattr -cr /Applications/Textra.app
```

This removes the quarantine flag that macOS adds to files downloaded from the internet. After that, the app opens normally.

> **Note:** `xattr` ships with macOS by default — no additional install needed.

---

#### Last resort: re-signing the app

> ⚠️ **You almost certainly don't need this.** Try the steps above first. Re-signing is only useful if the app genuinely refuses to launch *and* `xattr` didn't help.

The app ships with a valid ad-hoc signature, so macOS can verify its integrity. But if something went wrong during download or extraction, you can re-sign it locally:

1. Make sure `codesign` is available on your Mac. It ships with either **Xcode** or **Command Line Tools**. If you've never installed either, open Terminal and run:

```bash
xcode-select --install
```

A system dialog will appear — click Install and wait a few minutes.  
Requires ~2 GB of free disk space. You don't need an Apple ID — just click Install in the dialog.

2. Then re-sign the app:

```bash
codesign --force --sign - /Applications/Textra.app
```

> **Note:** This overwrites the app's original signature with a fresh ad-hoc one, generated on your machine. It works in most cases, but if the app contains nested frameworks, re-signing can occasionally break them. Prefer the System Settings method whenever possible.

Alternative: if you'd rather not touch Terminal at all, open `Textra.xcodeproj` in Xcode, pick **Sign to Run Locally** (or your personal team) under Signing & Capabilities if prompted, and hit **Cmd+R**.

---

## 🙏 Acknowledgements

Textra is a **clean-room** implementation: no third-party source code is copied, and no third-party SDKs are bundled. Conceptual inspiration and open specifications:

- **[Obsidian](https://obsidian.md)** and its community plugin ecosystem (Dataview, Tasks, Calendar/Periodic Notes, Templater, Kanban, Excalidraw, and others) — for the local-first vault paradigm and workflow ideas, reimplemented natively.
- **JSON Canvas 1.0** specification by Obsidian / Kepano (MIT) — for `.canvas` file support.
- **CommonMark** and **GitHub Flavored Markdown** specifications — for baseline Markdown syntax.
- **SuperMemo SM-2** algorithm (Piotr Wozniak, 1987) — for the spaced repetition scheduling formula.

See [ATTRIBUTIONS.md](ATTRIBUTIONS.md) for license notices and [DESIGN_INSPIRATION.md](DESIGN_INSPIRATION.md) for a deeper architecture overview.

---

## 📄 License

This project is licensed under the **GNU General Public License v3.0** (GPLv3) — see the [LICENSE](LICENSE) file for details.

---

*Thanks for stopping by. Textra is under active bug-fixing and development — if you run into any bugs or issues, feel free to report them and I'll be happy to fix them!* ✍️
