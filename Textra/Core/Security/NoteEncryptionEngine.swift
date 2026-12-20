//
//  NoteEncryptionEngine.swift
//  Textra
//
//  Pure-Swift AES-256-GCM + PBKDF2-HMAC-SHA256 encryption engine for self-describing,
//  vendor-lock-free Markdown (.md) notes and offline WebCrypto HTML decryption.
//

import Foundation
import CryptoKit
import CommonCrypto
import Security

/// JSON payload embedded inside an encrypted `.md` file's ```textra-encrypted fence.
public nonisolated struct EncryptedNoteEnvelope: Codable, Equatable, Sendable {
    public let v: Int
    public let cipher: String
    public let kdf: String
    public let iterations: Int
    public let salt: String
    public let nonce: String
    public let tag: String
    public let ciphertext: String

    public init(
        v: Int = NoteEncryptionEngine.currentVersion,
        cipher: String = NoteEncryptionEngine.cipherIdentifier,
        kdf: String = NoteEncryptionEngine.kdfIdentifier,
        iterations: Int = NoteEncryptionEngine.defaultIterations,
        salt: String,
        nonce: String,
        tag: String,
        ciphertext: String
    ) {
        self.v = v
        self.cipher = cipher
        self.kdf = kdf
        self.iterations = iterations
        self.salt = salt
        self.nonce = nonce
        self.tag = tag
        self.ciphertext = ciphertext
    }
}

/// Parsed metadata and envelope from an encrypted `.md` note.
public nonisolated struct EncryptedNoteHeader: Equatable, Sendable {
    public let version: Int
    public let hint: String?
    public let envelope: EncryptedNoteEnvelope

    public init(version: Int, hint: String?, envelope: EncryptedNoteEnvelope) {
        self.version = version
        self.hint = hint
        self.envelope = envelope
    }
}

/// Errors surfaced during note encryption, key derivation, or decryption.
public nonisolated enum NoteEncryptionError: LocalizedError, Equatable, Sendable {
    case emptyPassword
    case invalidFormat
    case unsupportedVersion(Int)
    case unsupportedAlgorithm(String)
    case keyDerivationFailed
    case randomGenerationFailed
    case wrongPasswordOrCorrupted

    public var errorDescription: String? {
        switch self {
        case .emptyPassword:
            return "Password cannot be empty."
        case .invalidFormat:
            return "This file is not a valid Textra encrypted Markdown envelope."
        case .unsupportedVersion(let version):
            return "Unsupported note encryption version (\(version))."
        case .unsupportedAlgorithm(let alg):
            return "Unsupported encryption algorithm or KDF (\(alg))."
        case .keyDerivationFailed:
            return "Failed to derive encryption key."
        case .randomGenerationFailed:
            return "Failed to generate cryptographically secure random bytes."
        case .wrongPasswordOrCorrupted:
            return "Incorrect password or corrupted encrypted note data."
        }
    }
}

/// Standard AES-256-GCM + PBKDF2-HMAC-SHA256 engine with self-describing UTF-8 `.md` output.
public nonisolated enum NoteEncryptionEngine {
    public static let currentVersion = 1
    public static let defaultIterations = 600_000
    public static let cipherIdentifier = "aes-256-gcm"
    public static let kdfIdentifier = "pbkdf2-sha256"
    public static let fenceIdentifier = "textra-encrypted"

    /// Fast check identifying whether `rawText` is a Textra encrypted Markdown note.
    public static func isEncryptedMarkdown(_ rawText: String) -> Bool {
        guard let fmRange = frontmatterBlockRange(in: rawText) else { return false }
        let frontmatter = String(rawText[fmRange])
        guard hasEncryptedFlag(inFrontmatter: frontmatter) else { return false }
        return extractFenceJSON(from: rawText) != nil
    }

    /// Reads the optional password hint from YAML frontmatter without needing the password.
    public static func extractHint(from rawText: String) -> String? {
        guard let fmRange = frontmatterBlockRange(in: rawText) else { return nil }
        let frontmatter = String(rawText[fmRange])
        for line in frontmatter.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.lowercased().hasPrefix("hint:") else { continue }
            var value = String(trimmed.dropFirst(5)).trimmingCharacters(in: .whitespaces)
            if value.count >= 2 && value.hasPrefix("\"") && value.hasSuffix("\"") {
                value = String(value.dropFirst().dropLast())
                value = unescapeYAMLDoubleQuoted(value)
            } else if value.count >= 2 && value.hasPrefix("'") && value.hasSuffix("'") {
                value = String(value.dropFirst().dropLast()).replacingOccurrences(of: "''", with: "'")
            }
            return value.isEmpty ? nil : value
        }
        return nil
    }

    /// Parses and validates the encrypted envelope embedded in `rawText`.
    public static func parseEnvelope(from rawText: String) throws -> EncryptedNoteHeader {
        guard let fmRange = frontmatterBlockRange(in: rawText) else {
            throw NoteEncryptionError.invalidFormat
        }
        let frontmatter = String(rawText[fmRange])
        guard hasEncryptedFlag(inFrontmatter: frontmatter) else {
            throw NoteEncryptionError.invalidFormat
        }
        guard let jsonString = extractFenceJSON(from: rawText),
              let jsonData = jsonString.data(using: .utf8) else {
            throw NoteEncryptionError.invalidFormat
        }

        let envelope: EncryptedNoteEnvelope
        do {
            envelope = try JSONDecoder().decode(EncryptedNoteEnvelope.self, from: jsonData)
        } catch {
            throw NoteEncryptionError.invalidFormat
        }

        guard envelope.v == currentVersion else {
            throw NoteEncryptionError.unsupportedVersion(envelope.v)
        }
        guard envelope.cipher.lowercased() == cipherIdentifier else {
            throw NoteEncryptionError.unsupportedAlgorithm(envelope.cipher)
        }
        guard envelope.kdf.lowercased() == kdfIdentifier else {
            throw NoteEncryptionError.unsupportedAlgorithm(envelope.kdf)
        }
        guard envelope.iterations >= 1_000 else {
            throw NoteEncryptionError.invalidFormat
        }

        return EncryptedNoteHeader(
            version: envelope.v,
            hint: extractHint(from: rawText),
            envelope: envelope
        )
    }

    /// Generates `count` cryptographically secure random bytes.
    public static func randomBytes(count: Int) throws -> Data {
        guard count > 0 else { return Data() }
        var bytes = [UInt8](repeating: 0, count: count)
        let status = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        guard status == errSecSuccess else {
            throw NoteEncryptionError.randomGenerationFailed
        }
        return Data(bytes)
    }

    /// Derives a 256-bit symmetric key using PBKDF2-HMAC-SHA256 (`CommonCrypto`).
    public static func deriveKey(password: String, salt: Data, iterations: Int) throws -> SymmetricKey {
        guard !password.isEmpty else {
            throw NoteEncryptionError.emptyPassword
        }
        guard !salt.isEmpty, iterations >= 1_000 else {
            throw NoteEncryptionError.invalidFormat
        }

        let passwordBytes = Array(password.utf8)
        let saltBytes = Array(salt)
        var derivedBytes = [UInt8](repeating: 0, count: 32)

        let status = passwordBytes.withUnsafeBufferPointer { pwBuf in
            saltBytes.withUnsafeBufferPointer { saltBuf in
                let pwPtr = pwBuf.baseAddress.map { UnsafeRawPointer($0).assumingMemoryBound(to: Int8.self) }
                return CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    pwPtr,
                    passwordBytes.count,
                    saltBuf.baseAddress,
                    saltBytes.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    &derivedBytes,
                    derivedBytes.count
                )
            }
        }

        guard status == kCCSuccess else {
            throw NoteEncryptionError.keyDerivationFailed
        }
        return SymmetricKey(data: Data(derivedBytes))
    }

    /// Encrypts `plaintext` with a newly derived key from `password` and a fresh 16-byte random salt.
    public static func encrypt(
        plaintext: String,
        password: String,
        hint: String? = nil,
        iterations: Int = defaultIterations
    ) throws -> (markdown: String, key: SymmetricKey, salt: Data, iterations: Int) {
        let salt = try randomBytes(count: 16)
        let key = try deriveKey(password: password, salt: salt, iterations: iterations)
        let markdown = try encryptWithDerivedKey(
            plaintext: plaintext,
            key: key,
            salt: salt,
            iterations: iterations,
            hint: hint
        )
        return (markdown, key, salt, iterations)
    }

    /// Re-encrypts `plaintext` using an already-derived key and a fresh 12-byte random GCM nonce.
    public static func encryptWithDerivedKey(
        plaintext: String,
        key: SymmetricKey,
        salt: Data,
        iterations: Int,
        hint: String? = nil
    ) throws -> String {
        let nonceData = try randomBytes(count: 12)
        let nonce = try AES.GCM.Nonce(data: nonceData)
        let plaintextData = Data(plaintext.utf8)
        let sealedBox = try AES.GCM.seal(plaintextData, using: key, nonce: nonce)

        let envelope = EncryptedNoteEnvelope(
            v: currentVersion,
            cipher: cipherIdentifier,
            kdf: kdfIdentifier,
            iterations: iterations,
            salt: salt.base64EncodedString(),
            nonce: Data(sealedBox.nonce).base64EncodedString(),
            tag: sealedBox.tag.base64EncodedString(),
            ciphertext: sealedBox.ciphertext.base64EncodedString()
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        let jsonData = try encoder.encode(envelope)
        let jsonString = String(data: jsonData, encoding: .utf8) ?? "{}"

        let cleanedHint = hint?.trimmingCharacters(in: .whitespacesAndNewlines)
        var lines: [String] = [
            "---",
            "textra_encrypted: true",
            "encryption_version: \(currentVersion)"
        ]
        if let cleanedHint, !cleanedHint.isEmpty {
            lines.append("hint: \"\(escapeYAMLDoubleQuoted(cleanedHint))\"")
        }
        lines.append("---")
        lines.append("")
        lines.append("> 🔒 **Encrypted Note (Textra v\(currentVersion))**")
        lines.append("> This note is encrypted with `AES-256-GCM` (`PBKDF2-HMAC-SHA256`).")
        lines.append("> Open in Textra or decrypt offline with any standard AES-256-GCM + PBKDF2 decoder.")
        lines.append("")
        lines.append("```\(fenceIdentifier)")
        lines.append(jsonString)
        lines.append("```")
        lines.append("")

        return lines.joined(separator: "\n")
    }

    /// Decrypts an encrypted Markdown envelope using `password`.
    public static func decrypt(
        rawText: String,
        password: String
    ) throws -> (plaintext: String, key: SymmetricKey, header: EncryptedNoteHeader) {
        guard !password.isEmpty else {
            throw NoteEncryptionError.emptyPassword
        }
        let header = try parseEnvelope(from: rawText)
        guard let saltData = Data(base64Encoded: header.envelope.salt), !saltData.isEmpty else {
            throw NoteEncryptionError.invalidFormat
        }
        let key = try deriveKey(password: password, salt: saltData, iterations: header.envelope.iterations)
        let (plaintext, _) = try decryptWithDerivedKey(rawText: rawText, key: key, parsedHeader: header)
        return (plaintext, key, header)
    }

    /// Decrypts an encrypted Markdown envelope using an already-derived key in RAM.
    public static func decryptWithDerivedKey(
        rawText: String,
        key: SymmetricKey,
        parsedHeader: EncryptedNoteHeader? = nil
    ) throws -> (plaintext: String, header: EncryptedNoteHeader) {
        let header = try parsedHeader ?? parseEnvelope(from: rawText)
        guard let nonceData = Data(base64Encoded: header.envelope.nonce),
              let tagData = Data(base64Encoded: header.envelope.tag),
              let cipherData = Data(base64Encoded: header.envelope.ciphertext),
              nonceData.count == 12,
              tagData.count == 16 else {
            throw NoteEncryptionError.invalidFormat
        }

        let nonce: AES.GCM.Nonce
        do {
            nonce = try AES.GCM.Nonce(data: nonceData)
        } catch {
            throw NoteEncryptionError.invalidFormat
        }

        let sealedBox: AES.GCM.SealedBox
        do {
            sealedBox = try AES.GCM.SealedBox(nonce: nonce, ciphertext: cipherData, tag: tagData)
        } catch {
            throw NoteEncryptionError.invalidFormat
        }

        let decryptedData: Data
        do {
            decryptedData = try AES.GCM.open(sealedBox, using: key)
        } catch {
            throw NoteEncryptionError.wrongPasswordOrCorrupted
        }

        guard let plaintext = String(data: decryptedData, encoding: .utf8) else {
            throw NoteEncryptionError.wrongPasswordOrCorrupted
        }

        return (plaintext, header)
    }

    /// Generates a self-contained single-file HTML/WebCrypto decryptor that works completely offline in any browser.
    public static func generateOfflineDecryptorHTML() -> String {
        return """
        <!DOCTYPE html>
        <html lang="en">
        <head>
          <meta charset="utf-8" />
          <meta name="viewport" content="width=device-width, initial-scale=1" />
          <title>Textra Offline Note Decryptor (AES-256-GCM + PBKDF2)</title>
          <style>
            :root { color-scheme: light dark; font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; }
            body { max-width: 780px; margin: 36px auto; padding: 0 20px; line-height: 1.5; }
            h1 { font-size: 1.35rem; margin-bottom: 6px; }
            p.sub { opacity: 0.75; margin-top: 0; font-size: 0.92rem; }
            label { display: block; font-weight: 600; margin-top: 14px; margin-bottom: 6px; font-size: 0.9rem; }
            textarea, input[type="password"], input[type="file"] {
              width: 100%; box-sizing: border-box; font-family: ui-monospace, SFMono-Regular, Menlo, monospace;
              font-size: 0.86rem; padding: 10px; border-radius: 8px; border: 1px solid rgba(128,128,128,0.35);
            }
            textarea { min-height: 170px; resize: vertical; }
            .row { display: flex; gap: 10px; align-items: center; margin-top: 14px; flex-wrap: wrap; }
            button {
              padding: 9px 16px; border-radius: 8px; border: none; font-weight: 600; cursor: pointer;
              background: #0a84ff; color: #fff;
            }
            button.secondary { background: rgba(128,128,128,0.2); color: inherit; }
            .status { margin-top: 12px; font-size: 0.9rem; }
            .error { color: #ff453a; }
            .ok { color: #30d158; }
          </style>
        </head>
        <body>
          <h1>Textra Offline Note Decryptor</h1>
          <p class="sub">100% offline Web Crypto API (<code>PBKDF2-HMAC-SHA256</code> + <code>AES-256-GCM</code>). Nothing leaves your browser.</p>

          <label for="fileInput">Choose encrypted <code>.md</code> file (or paste contents below)</label>
          <input id="fileInput" type="file" accept=".md,.markdown,.txt" />

          <label for="rawInput">Encrypted Markdown Content</label>
          <textarea id="rawInput" placeholder="Paste the full .md file text containing ```textra-encrypted ... ```"></textarea>

          <label for="passwordInput">Password</label>
          <input id="passwordInput" type="password" placeholder="Enter note password..." />

          <div class="row">
            <button id="decryptBtn" type="button">Decrypt Note</button>
            <button id="copyBtn" type="button" class="secondary" hidden>Copy Plaintext</button>
            <button id="downloadBtn" type="button" class="secondary" hidden>Download .md</button>
          </div>
          <div id="status" class="status"></div>

          <label for="outputArea">Decrypted Markdown</label>
          <textarea id="outputArea" readonly placeholder="Decrypted note text will appear here..."></textarea>

          <script>
            const fileInput = document.getElementById('fileInput');
            const rawInput = document.getElementById('rawInput');
            const passwordInput = document.getElementById('passwordInput');
            const decryptBtn = document.getElementById('decryptBtn');
            const copyBtn = document.getElementById('copyBtn');
            const downloadBtn = document.getElementById('downloadBtn');
            const statusEl = document.getElementById('status');
            const outputArea = document.getElementById('outputArea');

            fileInput.addEventListener('change', async (e) => {
              const f = e.target.files && e.target.files[0];
              if (!f) return;
              rawInput.value = await f.text();
              statusEl.textContent = 'Loaded ' + f.name;
              statusEl.className = 'status';
            });

            function b64ToBytes(b64) {
              const bin = atob(b64);
              const bytes = new Uint8Array(bin.length);
              for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
              return bytes;
            }

            function parseEnvelope(md) {
              const match = md.match(/```textra-encrypted\\s*\\n([\\s\\S]*?)\\n```/);
              if (!match) throw new Error('Missing ```textra-encrypted block.');
              const env = JSON.parse(match[1]);
              if (env.v !== 1 || env.cipher !== 'aes-256-gcm' || env.kdf !== 'pbkdf2-sha256') {
                throw new Error('Unsupported encryption format or version.');
              }
              return env;
            }

            async function decryptNote() {
              statusEl.textContent = 'Deriving key and decrypting...';
              statusEl.className = 'status';
              outputArea.value = '';
              copyBtn.hidden = true;
              downloadBtn.hidden = true;

              try {
                const pw = passwordInput.value;
                if (!pw) throw new Error('Password is required.');
                const env = parseEnvelope(rawInput.value);
                const salt = b64ToBytes(env.salt);
                const nonce = b64ToBytes(env.nonce);
                const tag = b64ToBytes(env.tag);
                const ciphertext = b64ToBytes(env.ciphertext);
                const combined = new Uint8Array(ciphertext.length + tag.length);
                combined.set(ciphertext, 0);
                combined.set(tag, ciphertext.length);

                const enc = new TextEncoder();
                const baseKey = await window.crypto.subtle.importKey(
                  'raw', enc.encode(pw), 'PBKDF2', false, ['deriveKey']
                );
                const aesKey = await window.crypto.subtle.deriveKey(
                  { name: 'PBKDF2', salt, iterations: env.iterations, hash: 'SHA-256' },
                  baseKey,
                  { name: 'AES-GCM', length: 256 },
                  false,
                  ['decrypt']
                );
                const plainBuf = await window.crypto.subtle.decrypt(
                  { name: 'AES-GCM', iv: nonce, tagLength: 128 },
                  aesKey,
                  combined
                );
                const text = new TextDecoder().decode(plainBuf);
                outputArea.value = text;
                copyBtn.hidden = false;
                downloadBtn.hidden = false;
                statusEl.textContent = 'Decrypted successfully.';
                statusEl.className = 'status ok';
              } catch (err) {
                statusEl.textContent = 'Decryption failed: ' + (err.message || 'Wrong password or corrupted note.');
                statusEl.className = 'status error';
              }
            }

            decryptBtn.addEventListener('click', decryptNote);
            passwordInput.addEventListener('keydown', (e) => { if (e.key === 'Enter') decryptNote(); });
            copyBtn.addEventListener('click', async () => {
              await navigator.clipboard.writeText(outputArea.value);
              statusEl.textContent = 'Plaintext copied to clipboard.';
              statusEl.className = 'status ok';
            });
            downloadBtn.addEventListener('click', () => {
              const blob = new Blob([outputArea.value], { type: 'text/markdown;charset=utf-8' });
              const a = document.createElement('a');
              a.href = URL.createObjectURL(blob);
              a.download = 'decrypted-note.md';
              a.click();
              URL.revokeObjectURL(a.href);
            });
          </script>
        </body>
        </html>
        """
    }

    // MARK: - Private Parsing & YAML Helpers

    private static func frontmatterBlockRange(in rawText: String) -> Range<String.Index>? {
        let normalized = rawText.replacingOccurrences(of: "\r\n", with: "\n")
        // Quick guard: must start with `---` line.
        guard rawText.hasPrefix("---\n") || rawText.hasPrefix("---\r\n") else { return nil }
        _ = normalized

        var lineStart = rawText.startIndex
        guard let firstNewline = rawText[lineStart...].firstIndex(of: "\n") else { return nil }
        let firstLine = rawText[lineStart..<firstNewline].trimmingCharacters(in: .whitespacesAndNewlines)
        guard firstLine == "---" else { return nil }

        let bodyStart = rawText.index(after: firstNewline)
        lineStart = bodyStart
        while lineStart < rawText.endIndex {
            let nextNewline = rawText[lineStart...].firstIndex(of: "\n") ?? rawText.endIndex
            let line = rawText[lineStart..<nextNewline].trimmingCharacters(in: .whitespacesAndNewlines)
            if line == "---" {
                return bodyStart..<lineStart
            }
            if nextNewline == rawText.endIndex { break }
            lineStart = rawText.index(after: nextNewline)
        }
        return nil
    }

    private static func hasEncryptedFlag(inFrontmatter frontmatter: String) -> Bool {
        for line in frontmatter.components(separatedBy: .newlines) {
            let trimmed = line.trimmingCharacters(in: .whitespaces).lowercased()
            if trimmed == "textra_encrypted: true" || trimmed == "textra_encrypted: \"true\"" {
                return true
            }
        }
        return false
    }

    private static func extractFenceJSON(from rawText: String) -> String? {
        let normalized = rawText.replacingOccurrences(of: "\r\n", with: "\n")
        let lines = normalized.components(separatedBy: "\n")
        var insideFence = false
        var collected: [String] = []

        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if !insideFence {
                if trimmed == "```\(fenceIdentifier)" {
                    insideFence = true
                }
            } else {
                if trimmed == "```" {
                    let payload = collected.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                    return payload.isEmpty ? nil : payload
                }
                collected.append(line)
            }
        }
        return nil
    }

    private static func escapeYAMLDoubleQuoted(_ raw: String) -> String {
        raw.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\r", with: "")
    }

    private static func unescapeYAMLDoubleQuoted(_ raw: String) -> String {
        var result = ""
        var escaping = false
        for ch in raw {
            if escaping {
                switch ch {
                case "n": result.append("\n")
                case "\\": result.append("\\")
                case "\"": result.append("\"")
                default: result.append(ch)
                }
                escaping = false
            } else if ch == "\\" {
                escaping = true
            } else {
                result.append(ch)
            }
        }
        if escaping { result.append("\\") }
        return result
    }
}
