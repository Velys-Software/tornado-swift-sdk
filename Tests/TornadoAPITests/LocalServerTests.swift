import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import TornadoAPI

/// The behaviour of the real URLSession, against a server on this machine.
final class LocalServerTests: XCTestCase {
    private static let usage = LocalServer.answer(200, #"{"client_name":"c","usage_count":3,"storage_usage_gb":0}"#)

    private func startServer(_ respond: @escaping @Sendable (Int, String) -> String?) throws -> LocalServer {
        let server = try LocalServer(respond: respond)
        addTeardownBlock { server.stop() }
        return server
    }

    private func makeClient(_ server: LocalServer, requestTimeout: TimeInterval = 10, maxRetries: Int = 0) -> TornadoClient {
        TornadoClient(apiKey: testAPIKey, configuration: TornadoConfiguration(
            baseURL: server.baseURL, requestTimeout: requestTimeout,
            retryPolicy: RetryPolicy(maxRetries: maxRetries, initialDelay: 0.01)))
    }

    private func networkErrorCode(_ body: () async throws -> Void) async -> URLError.Code? {
        do {
            try await body()
            XCTFail("Expected an error")
        } catch TornadoError.network(let error) {
            return error.code
        } catch {
            XCTFail("Unexpected error \(error)")
        }
        return nil
    }

    func testRequestTimeoutIsApplied() async throws {
        let server = try startServer { _, _ in nil }
        for timeout in [0.5, 1.5] {
            let start = Date()
            let code = await networkErrorCode { _ = try await makeClient(server, requestTimeout: timeout).getUsage() }
            XCTAssertEqual(code, .timedOut)
            let elapsed = Date().timeIntervalSince(start)
            XCTAssertGreaterThan(elapsed, timeout * 0.9)
            XCTAssertLessThan(elapsed, 20)
        }
    }

    func testVeryLongRequestTimeoutIsAccepted() async throws {
        let server = try startServer { _, _ in Self.usage }
        let usage = try await makeClient(server, requestTimeout: .greatestFiniteMagnitude).getUsage()
        XCTAssertEqual(usage.usageCount, 3)
    }

    func testDroppedConnectionIsRetriedExceptForJobCreation() async throws {
        for dropped in ["", "HTTP/1.1 200 OK\r\nContent-Length: 100\r\n\r\n{"] {
            let server = try startServer { rank, _ in rank == 0 ? dropped : Self.usage }
            let usage = try await makeClient(server, maxRetries: 1).getUsage()
            XCTAssertEqual(usage.usageCount, 3)
            XCTAssertEqual(server.requests.count, 2)

            let creation = try startServer { rank, _ in
                rank == 0 ? dropped : LocalServer.answer(201, #"{"job_id":"duplicate"}"#)
            }
            _ = await networkErrorCode { _ = try await makeClient(creation, maxRetries: 1).createJob(url: "https://youtu.be/x") }
            XCTAssertEqual(creation.requests.count, 1)
        }
    }

    func testKeyIsNotSentToAnotherOrigin() async throws {
        let other = try startServer { _, _ in Self.usage }
        let target = other.baseURL.absoluteString
        let server = try startServer { _, _ in LocalServer.answer(302, headers: ["Location: \(target)/usage"]) }
        do {
            _ = try await makeClient(server).getUsage()
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual((error as? TornadoError)?.apiError?.statusCode, 302, "\(error)")
        }
        XCTAssertEqual(other.requests, [])
    }

    func testCancellationStopsARequestInFlight() async throws {
        let server = try startServer { _, _ in nil }
        let client = makeClient(server, requestTimeout: 30)
        let start = Date()
        let task = Task { try await client.getUsage() }
        while server.requests.isEmpty, Date().timeIntervalSince(start) < 10 {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 20)
    }
}
