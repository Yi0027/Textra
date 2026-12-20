//
//  MCPLocalServer.swift
//  Textra
//
//  Native Network.framework (NWListener) localhost-only Streamable HTTP server for MCP.
//  Enforces 127.0.0.1 loopback binding, connection limits, read timeouts, Host/Origin
//  validation, and constant-time Bearer token verification.
//

#if os(macOS)
import Foundation
import Network

/// Embedded localhost HTTP listener hosting Textra's MCP endpoint (`/mcp`).
public nonisolated final class MCPLocalServer: @unchecked Sendable {
    public typealias RequestExecutor = @MainActor @Sendable (Data) async -> MCPDispatchOutcome

    private let queue = DispatchQueue(label: "textra.mcp.localserver", qos: .userInitiated)
    private let stateLock = NSLock()
    private let maxConcurrentConnections = 16
    private let connectionTimeoutSeconds: TimeInterval = 15

    private var listener: NWListener?
    private var activeSessions: [UUID: ConnectionSession] = [:]
    private var currentPort: Int = MCPBridgeSettings.defaultPort
    private var requireBearerAuth: Bool = true
    private var bearerToken: String = ""
    private var requestExecutor: RequestExecutor?
    private var statusHandler: (@MainActor @Sendable (MCPServerStatus) -> Void)?

    public init() {}

    deinit {
        listener?.cancel()
    }

    /// Starts (or restarts) the loopback HTTP listener on `127.0.0.1:<port>`.
    public func start(
        port: Int,
        requireBearerAuth: Bool,
        bearerToken: String,
        executor: @escaping RequestExecutor,
        onStatusChange: @escaping @MainActor @Sendable (MCPServerStatus) -> Void
    ) {
        stop(notify: false)

        let clamped = MCPBridgeSettings.clampedPort(port)
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamped)) else {
            Task { @MainActor in
                onStatusChange(.failed("Invalid port \(port)."))
            }
            return
        }

        stateLock.lock()
        self.currentPort = clamped
        self.requireBearerAuth = requireBearerAuth
        self.bearerToken = bearerToken
        self.requestExecutor = executor
        self.statusHandler = onStatusChange
        stateLock.unlock()

        Task { @MainActor in
            onStatusChange(.starting)
        }

        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            // Restrict listening strictly to IPv4 loopback (127.0.0.1).
            params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: nwPort)

            let newListener = try NWListener(using: params)
            newListener.stateUpdateHandler = { [weak self] newState in
                guard let self else { return }
                self.handleListenerState(newState, port: clamped)
            }
            newListener.newConnectionHandler = { [weak self] connection in
                self?.accept(connection: connection)
            }

            stateLock.lock()
            self.listener = newListener
            stateLock.unlock()

            newListener.start(queue: queue)
        } catch {
            Task { @MainActor in
                onStatusChange(.failed(error.localizedDescription))
            }
        }
    }

    /// Updates auth config live without restarting the listening socket.
    public func updateSecurityConfig(requireBearerAuth: Bool, bearerToken: String) {
        stateLock.lock()
        self.requireBearerAuth = requireBearerAuth
        self.bearerToken = bearerToken
        stateLock.unlock()
    }

    /// Stops the listener and resets status to `.stopped`.
    public func stop(notify: Bool = true) {
        stateLock.lock()
        let activeListener = listener
        listener = nil
        let sessionsToClose = Array(activeSessions.values)
        activeSessions.removeAll()
        let callback = statusHandler
        stateLock.unlock()

        activeListener?.cancel()
        for session in sessionsToClose {
            session.cancelImmediately()
        }

        if notify, let callback {
            Task { @MainActor in
                callback(.stopped)
            }
        }
    }

    // MARK: - Listener & Connection Handling

    private func handleListenerState(_ state: NWListener.State, port: Int) {
        stateLock.lock()
        let callback = statusHandler
        stateLock.unlock()
        guard let callback else { return }

        switch state {
        case .ready:
            Task { @MainActor in
                callback(.running(port: port))
            }
        case .failed(let error):
            stop(notify: false)
            Task { @MainActor in
                callback(.failed(error.localizedDescription))
            }
        case .cancelled:
            Task { @MainActor in
                callback(.stopped)
            }
        default:
            break
        }
    }

    private func accept(connection: NWConnection) {
        stateLock.lock()
        if activeSessions.count >= maxConcurrentConnections {
            stateLock.unlock()
            let busyResponse = MCPHTTPCodec.jsonErrorResponse(
                statusCode: 503,
                reason: "Service Unavailable",
                message: "Too many concurrent local MCP connections."
            )
            connection.start(queue: queue)
            connection.send(content: busyResponse, completion: .contentProcessed { _ in
                connection.cancel()
            })
            return
        }

        let sessionID = UUID()
        let session = ConnectionSession(
            connection: connection,
            queue: queue,
            timeoutSeconds: connectionTimeoutSeconds,
            onFinish: { [weak self] in
                guard let self else { return }
                self.stateLock.lock()
                self.activeSessions.removeValue(forKey: sessionID)
                self.stateLock.unlock()
            },
            requestProcessor: { [weak self] request in
                await self?.processHTTPRequest(request) ?? MCPHTTPCodec.jsonErrorResponse(
                    statusCode: 503,
                    reason: "Service Unavailable",
                    message: "Server unavailable."
                )
            }
        )
        activeSessions[sessionID] = session
        stateLock.unlock()

        session.start()
    }

    private func snapshotRequestConfig() -> (port: Int, needsAuth: Bool, expectedToken: String, executor: RequestExecutor?) {
        stateLock.withLock {
            (currentPort, requireBearerAuth, bearerToken, requestExecutor)
        }
    }

    private func processHTTPRequest(_ request: MCPHTTPRequest) async -> Data {
        let (port, needsAuth, expectedToken, executor) = snapshotRequestConfig()

        // Anti-DNS-rebinding Host validation
        guard MCPHTTPCodec.isAllowedLoopbackHost(request.header("host"), expectedPort: port) else {
            return MCPHTTPCodec.jsonErrorResponse(
                statusCode: 403,
                reason: "Forbidden",
                message: "Rejected invalid Host header."
            )
        }

        // Cross-origin browser guard (nil Origin is permitted for desktop/CLI clients)
        guard MCPHTTPCodec.isAllowedOrigin(request.header("origin")) else {
            return MCPHTTPCodec.jsonErrorResponse(
                statusCode: 403,
                reason: "Forbidden",
                message: "Rejected cross-origin request."
            )
        }

        // Optional CORS preflight for localhost web tools
        if request.method == "OPTIONS" {
            return MCPHTTPCodec.serializeResponse(
                statusCode: 204,
                reason: "No Content",
                headers: [
                    "Access-Control-Allow-Methods": "POST, OPTIONS",
                    "Access-Control-Allow-Headers": "Content-Type, Authorization, Accept, Mcp-Session-Id"
                ]
            )
        }

        guard request.method == "POST" else {
            return MCPHTTPCodec.jsonErrorResponse(
                statusCode: 405,
                reason: "Method Not Allowed",
                message: "Use HTTP POST /mcp with JSON-RPC 2.0."
            )
        }

        guard request.path == "/mcp" || request.path == "/" else {
            return MCPHTTPCodec.jsonErrorResponse(
                statusCode: 404,
                reason: "Not Found",
                message: "MCP endpoint is available at /mcp."
            )
        }

        if needsAuth {
            guard let supplied = MCPHTTPCodec.extractBearerToken(from: request.header("authorization")),
                  MCPTokenGenerator.constantTimeEquals(supplied, expectedToken) else {
                return MCPHTTPCodec.serializeResponse(
                    statusCode: 401,
                    reason: "Unauthorized",
                    headers: [
                        "WWW-Authenticate": "Bearer realm=\"Textra MCP\"",
                        "Content-Type": "application/json; charset=utf-8"
                    ],
                    body: Data("{\"error\":\"Missing or invalid Bearer token.\"}".utf8)
                )
            }
        }

        guard MCPHTTPCodec.acceptsJSONResponse(request.header("accept")) else {
            return MCPHTTPCodec.jsonErrorResponse(
                statusCode: 406,
                reason: "Not Acceptable",
                message: "Accept header must include application/json."
            )
        }

        guard let executor else {
            return MCPHTTPCodec.jsonErrorResponse(
                statusCode: 503,
                reason: "Service Unavailable",
                message: "MCP handler is not attached."
            )
        }

        let outcome = await executor(request.body)
        switch outcome {
        case .acceptedNotification:
            return MCPHTTPCodec.serializeResponse(statusCode: 202, reason: "Accepted")
        case .jsonResponse(let statusCode, let data):
            let reason = statusCode == 200 ? "OK" : "Bad Request"
            return MCPHTTPCodec.serializeResponse(
                statusCode: statusCode,
                reason: reason,
                headers: ["Content-Type": "application/json; charset=utf-8"],
                body: data
            )
        }
    }

    // MARK: - Per-Connection State Machine

    private final class ConnectionSession: @unchecked Sendable {
        private let connection: NWConnection
        private let queue: DispatchQueue
        private let timeoutSeconds: TimeInterval
        private let onFinish: @Sendable () -> Void
        private let requestProcessor: @Sendable (MCPHTTPRequest) async -> Data

        private var buffer = Data()
        private var timeoutWorkItem: DispatchWorkItem?
        private var didFinish = false

        init(
            connection: NWConnection,
            queue: DispatchQueue,
            timeoutSeconds: TimeInterval,
            onFinish: @escaping @Sendable () -> Void,
            requestProcessor: @escaping @Sendable (MCPHTTPRequest) async -> Data
        ) {
            self.connection = connection
            self.queue = queue
            self.timeoutSeconds = timeoutSeconds
            self.onFinish = onFinish
            self.requestProcessor = requestProcessor
        }

        func cancelImmediately() {
            queue.async { [weak self] in
                self?.finish()
            }
        }

        func start() {
            scheduleTimeout()
            connection.stateUpdateHandler = { [weak self] state in
                switch state {
                case .ready:
                    self?.receiveNext()
                case .failed, .cancelled:
                    self?.finish()
                default:
                    break
                }
            }
            connection.start(queue: queue)
        }

        private func scheduleTimeout() {
            timeoutWorkItem?.cancel()
            let item = DispatchWorkItem { [weak self] in
                guard let self, !self.didFinish else { return }
                let errData = MCPHTTPCodec.jsonErrorResponse(
                    statusCode: 408,
                    reason: "Request Timeout",
                    message: "Local MCP request timed out."
                )
                self.sendAndClose(errData)
            }
            timeoutWorkItem = item
            queue.asyncAfter(deadline: .now() + timeoutSeconds, execute: item)
        }

        private func receiveNext() {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 64 * 1024) { [weak self] chunk, _, isComplete, error in
                guard let self, !self.didFinish else { return }
                if let chunk, !chunk.isEmpty {
                    self.buffer.append(chunk)
                    self.scheduleTimeout()
                }

                switch MCPHTTPCodec.parseRequest(from: self.buffer) {
                case .complete(let request, _):
                    self.timeoutWorkItem?.cancel()
                    Task { [weak self] in
                        guard let self else { return }
                        let responseData = await self.requestProcessor(request)
                        self.queue.async {
                            self.sendAndClose(responseData)
                        }
                    }
                case .invalid(let statusCode, let message):
                    self.timeoutWorkItem?.cancel()
                    let errData = MCPHTTPCodec.jsonErrorResponse(
                        statusCode: statusCode,
                        reason: "Bad Request",
                        message: message
                    )
                    self.sendAndClose(errData)
                case .incomplete:
                    if isComplete || error != nil {
                        self.finish()
                    } else {
                        self.receiveNext()
                    }
                }
            }
        }

        private func sendAndClose(_ data: Data) {
            guard !didFinish else { return }
            connection.send(content: data, completion: .contentProcessed { [weak self] _ in
                self?.finish()
            })
        }

        private func finish() {
            guard !didFinish else { return }
            didFinish = true
            timeoutWorkItem?.cancel()
            timeoutWorkItem = nil
            connection.cancel()
            onFinish()
        }
    }
}
#endif
