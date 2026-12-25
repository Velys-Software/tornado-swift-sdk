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
    /// `false` for requests that create jobs: a retry could create a duplicate.
    var isIdempotent: Bool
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
final class SameOriginRedirectGuard: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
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
        completionHandler(sameOrigin && sameMethod ? request : nil)
    }
}

/// Holds a data task so that task cancellation can reach it.
final class DataTaskBox: @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionDataTask?
    private var cancelled = false

    func start(_ newTask: URLSessionDataTask) {
        lock.lock()
        task = newTask
        let alreadyCancelled = cancelled
        lock.unlock()
        newTask.resume()
        if alreadyCancelled { newTask.cancel() }
    }

    func cancel() {
        lock.lock()
        cancelled = true
        let current = task
        lock.unlock()
        current?.cancel()
    }
}

extension URLSession {
    /// `data(for:)` built on the completion-handler API, available on every platform
    /// this package supports, with task cancellation.
    func tornadoData(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let box = DataTaskBox()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<(Data, HTTPURLResponse), Error>) in
                let task = dataTask(with: request) { data, response, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else if let http = response as? HTTPURLResponse {
                        continuation.resume(returning: (data ?? Data(), http))
                    } else {
                        continuation.resume(throwing: URLError(.badServerResponse))
                    }
                }
                box.start(task)
            }
        } onCancel: {
            box.cancel()
        }
    }
}

extension URLError {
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
