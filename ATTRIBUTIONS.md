# Attributions & Open Specifications

Textra is built with **zero third-party SDKs** using Apple system frameworks and original Swift code. This file records open specifications, algorithms, and standard formats where attribution or license notices apply.

---

## 1. JSON Canvas Format (`.canvas`) — Version 1.0
Textra supports reading and writing `.canvas` files conforming to the open **JSON Canvas 1.0** specification (`https://jsoncanvas.org/`).

- **Specification Author**: Obsidian / Kepano (`https://github.com/obsidianmd/jsoncanvas`)
- **License**: MIT License

```text
MIT License

Copyright (c) 2024 Obsidian

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

---

## 2. Markdown Specifications
- **CommonMark Specification** (`https://spec.commonmark.org/`): Baseline block and inline Markdown syntax implemented in Textra's pure-Swift parser and serializer.
- **GitHub Flavored Markdown (GFM)** (`https://github.github.com/gfm/`): Tables, task list items, strikethrough, and autolinks.

---

## 3. Spaced Repetition Scheduling Algorithm
- **SuperMemo SM-2 Algorithm** (Piotr Wozniak, 1987, `https://www.supermemo.com/en/blog/application-of-a-computer-to-improve-the-results-obtained-in-working-with-the-supermemo-method`): Conceptual scheduling formula used for Textra's built-in Spaced Repetition flashcard module.

---

## 4. Platform Frameworks
- Built exclusively against Apple's macOS system SDK (`SwiftUI`, `AppKit`, `Foundation`, `UniformTypeIdentifiers`, `PDFKit`, `CoreGraphics`, and system `SQLite3`). No external packages or third-party binaries are bundled.
