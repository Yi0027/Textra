//
//  MCPHTTPCodec.swift
//  Textra
//
//  Pure-Swift HTTP/1.1 frame parser, response serializer, and loopback security validators
//  (Host anti-DNS-rebinding, Origin CORS guard, and Bearer authentication extraction).
//

import Foundation

/// Parsed HTTP/1.1 request passed to the local MCP dispatcher.
public nonisolated struct MCPHTTPRequest: Equatable, Sendable {
    public let method: String
    public let path: String
    public let version: String
    public let headers: [String: String]
    public let body: Data

    public init(
        method: String,
        path: String,
        version: String = "HTTP/1.1",
        headers: [String: String] = [:],
        body: Data = Data()
    ) {
        self.method = method
        self.path = path
        self.version = version
        self.headers = headers
        self.body = body
    }

    public func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }
}

/// Incremental parsing result over an incoming TCP byte buffer.
public nonisolated enum MCPHTTPParseResult: Equatable, Sendable {
    case incomplete
    case complete(MCPHTTPRequest, consumedBytes: Int)
    case invalid(statusCode: Int, message: String)
}

public nonisolated enum MCPHTTPCodec {
    public static let maxHeaderBytes: Int = 16 * 1024
    public static let maxBodyBytes: Int = 4 * 1024 * 1024

    private static let crlfHeaderDelimiter = Data([0x0D, 0x0A, 0x0D, 0x0A])
    private static let lfHeaderDelimiter = Data([0x0A, 0x0A])

    /// Attempts to parse one complete HTTP/1.1 request from the prefix of `buffer`.
    public static func parseRequest(from buffer: Data) -> MCPHTTPParseResult {
        let delimiterRange: Range<Data.Index>
        let lineSeparator: String
        if let range = buffer.range(of: crlfHeaderDelimiter) {
            delimiterRange = range
            lineSeparator = "\r\n"
        } else if let range = buffer.range(of: lfHeaderDelimiter) {
            delimiterRange = range
            lineSeparator = "\n"
        } else {
            if buffer.count > maxHeaderBytes {
                return .invalid(statusCode: 431, message: "Request headers exceed limit.")
            }
            return .incomplete
        }

        let headerByteCount = buffer.distance(from: buffer.startIndex, to: delimiterRange.lowerBound)
        if headerByteCount > maxHeaderBytes {
            return .invalid(statusCode: 431, message: "Request headers exceed limit.")
        }

        let headerData = buffer[buffer.startIndex..<delimiterRange.lowerBound]
        guard let headerString = String(data: headerData, encoding: .utf8) else {
            return .invalid(statusCode: 400, message: "Malformed UTF-8 request headers.")
        }

        let lines = headerString.components(separatedBy: lineSeparator)
        guard let requestLine = lines.first, !requestLine.isEmpty else {
            return .invalid(statusCode: 400, message: "Missing HTTP request line.")
        }

        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: true)
        guard parts.count >= 2 else {
            return .invalid(statusCode: 400, message: "Malformed HTTP request line.")
        }

        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        let pathOnly = rawTarget.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? rawTarget
        let version = parts.count >= 3 ? String(parts[2]).uppercased() : "HTTP/1.1"
        guard version.hasPrefix("HTTP/1.") else {
            return .invalid(statusCode: 400, message: "Unsupported HTTP version.")
        }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            if line.isEmpty { continue }
            guard let colonIndex = line.firstIndex(of: ":") else {
                return .invalid(statusCode: 400, message: "Malformed header line.")
            }
            let key = line[..<colonIndex].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colonIndex)...].trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else {
                return .invalid(statusCode: 400, message: "Empty header name.")
            }
            if key == "transfer-encoding" && value.lowercased().contains("chunked") {
                return .invalid(statusCode: 501, message: "Chunked transfer encoding is not supported.")
            }
            if key == "content-length", let existing = headers[key], existing != value {
                return .invalid(statusCode: 400, message: "Conflicting Content-Length headers.")
            }
            headers[key] = value
        }

        let contentLength: Int
        if let rawLen = headers["content-length"] {
            let trimmedLen = rawLen.trimmingCharacters(in: .whitespaces)
            guard let parsedLen = Int(trimmedLen), parsedLen >= 0 else {
                return .invalid(statusCode: 400, message: "Invalid Content-Length header.")
            }
            if parsedLen > maxBodyBytes {
                return .invalid(statusCode: 413, message: "Request body exceeds 4 MB limit.")
            }
            contentLength = parsedLen
        } else {
            contentLength = 0
        }

        let bodyStart = delimiterRange.upperBound
        let availableBodyBytes = buffer.distance(from: bodyStart, to: buffer.endIndex)
        guard availableBodyBytes >= contentLength else {
            return .incomplete
        }

        let bodyEnd = buffer.index(bodyStart, offsetBy: contentLength)
        let body = Data(buffer[bodyStart..<bodyEnd])
        let consumed = buffer.distance(from: buffer.startIndex, to: bodyEnd)

        let request = MCPHTTPRequest(
            method: method,
            path: pathOnly,
            version: version,
            headers: headers,
            body: body
        )
        return .complete(request, consumedBytes: consumed)
    }

    /// Serializes a complete HTTP/1.1 response with safe no-cache headers.
    public static func serializeResponse(
        statusCode: Int,
        reason: String,
        headers: [String: String] = [:],
        body: Data = Data()
    ) -> Data {
        var mergedHeaders: [String: String] = [
            "Content-Length": "\(body.count)",
            "Connection": "close",
            "Cache-Control": "no-store"
        ]
        for (key, value) in headers {
            mergedHeaders[key] = value
        }

        var head = "HTTP/1.1 \(statusCode) \(reason)\r\n"
        for key in mergedHeaders.keys.sorted() {
            if let val = mergedHeaders[key] {
                head += "\(key): \(val)\r\n"
            }
        }
        head += "\r\n"

        var output = Data(head.utf8)
        output.append(body)
        return output
    }

    public static func jsonErrorResponse(statusCode: Int, reason: String, message: String) -> Data {
        let payload: [String: String] = ["error": message]
        let body = (try? JSONEncoder().encode(payload)) ?? Data("{\"error\":\"\(reason)\"}".utf8)
        return serializeResponse(
            statusCode: statusCode,
            reason: reason,
            headers: ["Content-Type": "application/json; charset=utf-8"],
            body: body
        )
    }

    // MARK: - Loopback Security Validation

    /// Validates the `Host` header against loopback names on the expected port to block DNS rebinding.
    public static func isAllowedLoopbackHost(_ hostHeader: String?, expectedPort: Int) -> Bool {
        guard let rawHost = hostHeader?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !rawHost.isEmpty else {
            return false
        }
        let allowed = Set([
            "127.0.0.1:\(expectedPort)",
            "localhost:\(expectedPort)",
            "[::1]:\(expectedPort)",
            "127.0.0.1",
            "localhost",
            "[::1]"
        ])
        return allowed.contains(rawHost)
    }

    /// Allows desktop/CLI MCP clients with no `Origin` header, while restricting browser `Origin` headers to loopback only.
    public static func isAllowedOrigin(_ originHeader: String?) -> Bool {
        guard let raw = originHeader?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return true
        }
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.lowercased() else {
            return false
        }
        return host == "127.0.0.1" || host == "localhost" || host == "::1"
    }

    /// Validates that `Accept` header permits `application/json` (including Streamable HTTP `application/json, text/event-stream` or `*/*`).
    public static func acceptsJSONResponse(_ acceptHeader: String?) -> Bool {
        guard let raw = acceptHeader?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty else {
            return true
        }
        return raw.contains("application/json") || raw.contains("*/*") || raw.contains("application/*")
    }

    /// Extracts `<token>` from `Authorization: Bearer <token>` (case-insensitive scheme).
    public static func extractBearerToken(from authorizationHeader: String?) -> String? {
        guard let raw = authorizationHeader?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        let parts = raw.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard parts.count == 2, parts[0].lowercased() == "bearer" else {
            return nil
        }
        let token = String(parts[1]).trimmingCharacters(in: .whitespacesAndNewlines)
        return token.isEmpty ? nil : token
    }
}
