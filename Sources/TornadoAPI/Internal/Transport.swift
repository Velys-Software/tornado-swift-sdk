import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// A request to the API, before the base URL and headers are applied.
struct Endpoint: Sendable {
    var method: String
    /// Path with every dynamic segment already percent-encoded.
    var path: String
    var queryItems: [URLQueryItem] = []
    var body: Data?
    var repetition: Repetition
}

/// What happens when the API receives the same request twice.
enum Repetition: Sendable {
    /// The same result as once: reads, and writes documented as repeatable.
    case harmless
    /// Nothing more is done, but the second answer is a `400` that hides the success of the first.
    case refused
    /// Another job is created and billed.
    case createsJobs
}

/// Clock and sleep used by the client. Replaced in tests.
struct ClientEnvironment: Sendable {
    /// Monotonic time in seconds.
    var now: @Sendable () -> TimeInterval
    /// Suspends the current task. Throws `CancellationError` when the task is cancelled.
    var sleep: @Sendable (TimeInterval) async throws -> Void

    static let live = ClientEnvironment(
        now: { ProcessInfo.processInfo.systemUptime },
        sleep: { seconds in
            guard seconds > 0 else { return }
            // Capped at about 30 years: a larger value does not fit in nanoseconds.
            try await Task.sleep(nanoseconds: UInt64(min(seconds, 1_000_000_000) * 1_000_000_000))
        }
    )
}

/// Percent-encodes one path segment so that an ID cannot change the request path.
func pathSegment(_ value: String, name: String) throws -> String {
    guard !value.isEmpty else { throw TornadoError.invalidArgument("\(name) must not be empty") }
    // Encoding leaves dots as they are, and URL normalization would remove these segments.
    guard value != ".", value != ".." else { throw TornadoError.invalidArgument("\(name) is not a valid ID") }
    let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
    guard let encoded = value.addingPercentEncoding(withAllowedCharacters: unreserved) else {
        throw TornadoError.invalidArgument("\(name) cannot be encoded")
    }
    return encoded
}

/// Refuses redirects to another origin, so that the `x-api-key` header is never
/// forwarded outside the configured API host, and redirects that change the method:
/// a `POST` sent again as a `GET` would report the creation as done.
///
/// On Linux, only a `GET` follows a redirect: another request would lose its body, and
/// would use the same connection again, on which libcurl can send it twice.
///
/// Also collects the responses. A completion handler would not do: on Linux it does not
/// tell that the status had arrived when the body is cut.
final class SessionDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var exchanges: [Int: Exchange] = [:]

    func add(_ exchange: Exchange) {
        lock.lock(); defer { lock.unlock() }
        exchanges[exchange.task.taskIdentifier] = exchange
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        let exchange = exchanges[dataTask.taskIdentifier]
        lock.unlock()
        exchange?.append(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let exchange = exchanges.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        exchange?.complete(error)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let from = task.originalRequest?.url
        let to = request.url
        let sameOrigin = from?.scheme?.lowercased() == to?.scheme?.lowercased()
            && from?.host?.lowercased() == to?.host?.lowercased()
            && from?.port == to?.port
        let sameMethod = task.originalRequest?.httpMethod == request.httpMethod
        #if canImport(FoundationNetworking)
        let canBeSentAgain = request.httpMethod == "GET"
        #else
        let canBeSentAgain = true
        #endif
        completionHandler(sameOrigin && sameMethod && canBeSentAgain ? request : nil)
    }
}

/// An attempt that ended without a complete response.
struct AttemptFailure: Error {
    let error: URLError
    /// Status of the response whose body was cut, or `nil` when none arrived.
    let statusCode: Int?
    /// `true` when the time limit of the attempt stopped it.
    let limitReached: Bool
}

/// One request in progress. Task cancellation and the time limit can reach it from any thread.
final class Exchange: @unchecked Sendable {
    typealias Continuation = CheckedContinuation<(Data, HTTPURLResponse), Error>

    let task: URLSessionDataTask
    private let lock = NSLock()
    private var continuation: Continuation?
    private var data = Data()
    private var cancelled = false
    private var limitReached = false

    init(_ task: URLSessionDataTask) { self.task = task }

    func start(_ continuation: Continuation) {
        lock.lock()
        self.continuation = continuation
        let alreadyCancelled = cancelled
        lock.unlock()
        task.resume()
        if alreadyCancelled { task.cancel() }
    }

    func cancel(limitReached: Bool = false) {
        lock.lock()
        cancelled = true
        if limitReached { self.limitReached = true }
        let started = continuation != nil
        lock.unlock()
        if started { task.cancel() }
    }

    func append(_ part: Data) {
        lock.lock(); defer { lock.unlock() }
        data.append(part)
    }

    func complete(_ error: Error?) {
        lock.lock()
        let response = task.response as? HTTPURLResponse
        let result: Result<(Data, HTTPURLResponse), Error>
        if error == nil, let response {
            result = .success((data, response))
        } else {
            result = .failure(AttemptFailure(
                error: limitReached ? URLError(.timedOut) : URLError.from(error ?? URLError(.badServerResponse)),
                statusCode: response?.statusCode, limitReached: limitReached))
        }
        let continuation = self.continuation
        self.continuation = nil
        lock.unlock()
        continuation?.resume(with: result)
    }
}

/// A `URLSession` with its delegate, invalidated when released.
final class Transport: @unchecked Sendable {
    // @unchecked: URLSession is thread-safe, but is not declared so on Linux before Swift 6.
    private let session: URLSession
    let delegate = SessionDelegate()

    init(_ configuration: URLSessionConfiguration) {
        session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    /// The same settings on connections that no other request has used.
    func unused() -> Transport { Transport(session.configuration) }

    /// Sends a request once, with task cancellation.
    ///
    /// - Parameter limit: Longest total duration, in seconds. The timeout of the request only
    ///   bounds the time without any data.
    /// - Throws: ``AttemptFailure``.
    func send(_ request: URLRequest, limit: TimeInterval?) async throws -> (Data, HTTPURLResponse) {
        let exchange = Exchange(session.dataTask(with: request))
        delegate.add(exchange)
        let timer = limit.map { seconds in
            let item = DispatchWorkItem { exchange.cancel(limitReached: true) }
            DispatchQueue.global().asyncAfter(deadline: .now() + min(seconds, 1_000_000_000), execute: item)
            return item
        }
        defer { timer?.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { exchange.start($0) }
        } onCancel: {
            exchange.cancel()
        }
    }
}

extension URLError {
    /// `true` when the request never reached the server.
    var isBeforeSending: Bool {
        switch code {
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .notConnectedToInternet: return true
        default: return false
        }
    }

    /// Converts any error raised by URLSession into a `URLError`.
    static func from(_ error: Error) -> URLError {
        if let urlError = error as? URLError { return urlError }
        let nsError = error as NSError
        guard nsError.domain == NSURLErrorDomain else {
            return URLError(.unknown, userInfo: [NSLocalizedDescriptionKey: nsError.localizedDescription])
        }
        // This initializer is failable on Linux and not on Apple platforms.
        let code: URLError.Code? = URLError.Code(rawValue: nsError.code)
        return URLError(code ?? .unknown, userInfo: nsError.userInfo)
    }
}
