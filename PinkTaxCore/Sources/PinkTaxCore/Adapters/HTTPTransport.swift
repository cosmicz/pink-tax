import Foundation

public enum AdapterError: Error, Equatable, Sendable {
    case missingKey(String)
    case http(status: Int, code: String?)
    case invalidResponse
    case invalidProduct
    case unavailableProduct
    case refusal
    case truncated
    case unreadableImage
}

public protocol HTTPTransport: Sendable {
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse)
}

public struct URLSessionTransport: HTTPTransport {
    private let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }
    public func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw AdapterError.invalidResponse }
        #if DEBUG
        if request.url?.host == "api.context.dev" {
            await DebugHTTPResponseCapture.shared.record(request:request,data:data,response:response)
        }
        #endif
        return (data, response)
    }
}

/// Shared by search and scrape, including across separate finder instances.
public actor RequestLimiter {
    public static let shared = RequestLimiter(limit: 10)
    private let limit: Int
    private var active = 0
    private struct Waiter {
        let id: UUID
        let continuation: CheckedContinuation<Void, Error>
    }
    private var waiters: [Waiter] = []

    public init(limit: Int) { precondition(limit > 0); self.limit = limit }

    public func run<T: Sendable>(_ operation: @Sendable () async throws -> T) async throws -> T {
        try await acquire()
        defer { release() }
        try Task.checkCancellation()
        return try await operation()
    }

    private func acquire() async throws {
        try Task.checkCancellation()
        if active < limit { active += 1; return }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiters.append(Waiter(id: id, continuation: continuation))
            }
        } onCancel: {
            Task { await self.cancel(id) }
        }
    }

    private func cancel(_ id: UUID) {
        guard let index = waiters.firstIndex(where: { $0.id == id }) else { return }
        waiters.remove(at: index).continuation.resume(throwing: CancellationError())
    }

    private func release() {
        if waiters.isEmpty { active -= 1 }
        else { waiters.removeFirst().continuation.resume() }
    }
}

enum HTTPDate {
    static func parse(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: value)
    }
}

public struct APIKeys: Sendable, CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public let openAI: String
    public let contextDev: String
    public var description: String { "APIKeys(<redacted>)" }
    public var debugDescription: String { description }
    public var customMirror: Mirror { Mirror(self, children:["openAI":"<redacted>", "contextDev":"<redacted>"]) }
    public init(environment: [String: String] = ProcessInfo.processInfo.environment,
                info: [String: String] = [:]) {
        openAI = Self.value("OPENAI_API_KEY", environment: environment, info: info)
        contextDev = Self.value("CONTEXT_DEV_API_KEY", environment: environment, info: info)
    }
    private static func value(_ key: String, environment: [String: String], info: [String: String]) -> String {
        let value = (environment[key] ?? info[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return value.contains("$(") ? "" : value
    }
}
