import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import TornadoAPI

/// A request captured by ``MockURLProtocol``.
struct RecordedRequest {
    let method: String
    let url: URL
    let headers: [String: String]
    let body: Data?

    func header(_ name: String) -> String? {
        headers.first { $0.key.caseInsensitiveCompare(name) == .orderedSame }?.value
    }

    var jsonBody: [String: Any]? {
        guard let body else { return nil }
        return (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
    }
}

/// A canned answer: an HTTP response or a transport error.
enum StubResponse {
    case http(status: Int, headers: [String: String], body: Data)
    case failure(URLError)
    case redirect(to: URL)

    static func json(_ status: Int, _ body: String, headers: [String: String] = [:]) -> StubResponse {
        var all = headers
        all["Content-Type"] = "application/json"
        return .http(status: status, headers: all, body: Data(body.utf8))
    }

    static func text(_ status: Int, _ body: String, headers: [String: String] = [:]) -> StubResponse {
        .http(status: status, headers: headers, body: Data(body.utf8))
    }
}

/// Simulated HTTP server: answers requests with queued stubs, in order, and records them.
/// No request leaves the process.
final class MockURLProtocol: URLProtocol {
    private static let lock = NSLock()
    private static var queue: [StubResponse] = []
    private static var recorded: [RecordedRequest] = []

    static func reset() {
        lock.lock(); defer { lock.unlock() }
        queue = []
        recorded = []
    }

    static func enqueue(_ responses: StubResponse...) {
        lock.lock(); defer { lock.unlock() }
        queue.append(contentsOf: responses)
    }

    static var requests: [RecordedRequest] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    private static func next(for request: RecordedRequest) -> StubResponse {
        lock.lock(); defer { lock.unlock() }
        recorded.append(request)
        guard !queue.isEmpty else {
            return .json(599, #"{"error":"no stub queued for this request"}"#)
        }
        return queue.removeFirst()
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let recordedRequest = RecordedRequest(
            method: request.httpMethod ?? "GET",
            url: request.url!,
            headers: request.allHTTPHeaderFields ?? [:],
            body: Self.readBody(of: request)
        )
        switch Self.next(for: recordedRequest) {
        case .http(let status, let headers, let body):
            let response = HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: body)
            client?.urlProtocolDidFinishLoading(self)
        case .failure(let error):
            client?.urlProtocol(self, didFailWithError: error)
        case .redirect(let target):
            let response = HTTPURLResponse(url: request.url!, statusCode: 302, httpVersion: "HTTP/1.1",
                                           headerFields: ["Location": target.absoluteString])!
            var redirected = request
            redirected.url = target
            client?.urlProtocol(self, wasRedirectedTo: redirected, redirectResponse: response)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data())
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}

    private static func readBody(of request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let read = stream.read(&buffer, maxLength: buffer.count)
            if read <= 0 { break }
            data.append(buffer, count: read)
        }
        return data
    }
}

/// Virtual clock: `sleep` records the requested delay and advances time instantly.
final class VirtualClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: TimeInterval = 1_000
    private var recordedSleeps: [TimeInterval] = []

    var sleeps: [TimeInterval] {
        lock.lock(); defer { lock.unlock() }
        return recordedSleeps
    }

    private func read() -> TimeInterval {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    private func advance(by seconds: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        recordedSleeps.append(seconds)
        current += seconds
    }

    var environment: ClientEnvironment {
        ClientEnvironment(
            now: { [self] in read() },
            sleep: { [self] seconds in advance(by: seconds) }
        )
    }
}

let testAPIKey = "sk_test_7f3a9c1e5b2d4f60_secret"

/// Base class: resets the simulated server and builds clients wired to it.
class MockedTestCase: XCTestCase {
    var clock: VirtualClock!

    override func setUp() {
        super.setUp()
        MockURLProtocol.reset()
        clock = VirtualClock()
    }

    func makeClient(retryPolicy: RetryPolicy = RetryPolicy(jitter: false),
                    baseURL: URL = URL(string: "https://api.test.invalid")!) -> TornadoClient {
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.protocolClasses = [MockURLProtocol.self]
        return TornadoClient(
            apiKey: testAPIKey,
            configuration: TornadoConfiguration(baseURL: baseURL, requestTimeout: 5, retryPolicy: retryPolicy),
            sessionConfiguration: sessionConfiguration,
            environment: clock.environment
        )
    }

    var lastRequest: RecordedRequest? { MockURLProtocol.requests.last }

    /// Runs `body` and returns the error it throws, failing the test if it does not throw.
    func captureError<T>(_ body: () async throws -> T, file: StaticString = #filePath, line: UInt = #line) async -> Error? {
        do {
            _ = try await body()
            XCTFail("Expected an error", file: file, line: line)
            return nil
        } catch {
            return error
        }
    }
}
