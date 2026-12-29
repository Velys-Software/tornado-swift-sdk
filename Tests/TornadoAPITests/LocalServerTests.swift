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
        for dropped in ["", "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 100\r\n\r\n{"] {
            let server = try startServer { rank, _ in rank == 0 ? dropped : Self.usage }
            let usage = try await makeClient(server, maxRetries: 1).getUsage()
            XCTAssertEqual(usage.usageCount, 3)
            XCTAssertEqual(server.requests.count, 2)

            let creation = try startServer { rank, _ in
                rank == 0 ? dropped : LocalServer.answer(201, #"{"job_id":"duplicate"}"#)
            }
            do {
                _ = try await makeClient(creation, maxRetries: 1).createJob(url: "https://youtu.be/x")
                XCTFail("Expected an error")
            } catch TornadoError.network where dropped.isEmpty {
            } catch TornadoError.decoding where !dropped.isEmpty {
            } catch {
                XCTFail("Unexpected error \(error)")
            }
            XCTAssertEqual(creation.requests.count, 1)
        }
    }

    /// The calls whose repetition is not harmless, by the start of their request line.
    private static let unrepeatable: [(line: String, call: @Sendable (TornadoClient) async throws -> Void)] = [
        ("POST /jobs ", { _ = try await $0.createJob(url: "https://youtu.be/x") }),
        ("POST /jobs/bulk ", { _ = try await $0.createBulkJobs(BulkJobRequest(jobs: ["https://youtu.be/x"])) }),
        ("POST /jobs/j/retry ", { _ = try await $0.retryJob(id: "j") }),
        ("DELETE /jobs/j ", { _ = try await $0.cancelJob(id: "j") }),
        ("DELETE /jobs/j/file ", { _ = try await $0.deleteJobFile(id: "j") }),
    ]

    /// An answer that every call of ``unrepeatable`` accepts.
    private static let accepted = LocalServer.answer(201, """
    {"job_id":"second","original_job_id":"j","status":"cancelled","batch_id":"b","total_jobs":1,"job_ids":["second"]}
    """)

    func testNetworkLayerDoesNotResendOnAReusedConnection() async throws {
        for (line, call) in Self.unrepeatable {
            let server = try startServer { rank, _ in
                switch rank {
                case 0: return LocalServer.answer(200, #"{"client_name":"c","usage_count":3,"storage_usage_gb":0}"#, keepAlive: true)
                case 1: return ""
                default: return Self.accepted
                }
            }
            let client = makeClient(server)
            _ = try await client.getUsage()
            _ = await networkErrorCode { try await call(client) }
            XCTAssertEqual(server.requests.filter { $0.hasPrefix(line) }.count, 1, line)
        }
    }

    func testRetryOfACreationDoesNotReuseItsConnection() async throws {
        let server = try startServer { rank, _ in
            switch rank {
            case 0: return LocalServer.answer(429, "{}", headers: ["Retry-After: 0"], keepAlive: true)
            case 1: return ""
            default: return Self.accepted
            }
        }
        _ = await networkErrorCode { _ = try await makeClient(server, maxRetries: 1).retryJob(id: "j") }
        XCTAssertEqual(server.requests.count, 2)
    }

    #if canImport(FoundationNetworking)
    func testRedirectedCreationIsNotSentAgain() async throws {
        let server = try startServer { rank, _ in
            switch rank {
            case 0: return LocalServer.answer(307, headers: ["Location: /elsewhere"], keepAlive: true)
            case 1: return ""
            default: return Self.accepted
            }
        }
        do {
            _ = try await makeClient(server).retryJob(id: "j")
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual((error as? TornadoError)?.apiError?.statusCode, 307, "\(error)")
        }
        XCTAssertEqual(server.requests.count, 1)
    }

    func testSessionsOfCreationsAreReleased() async throws {
        func openFiles() throws -> Int { try FileManager.default.contentsOfDirectory(atPath: "/proc/self/fd").count }
        let server = try startServer { _, _ in
            LocalServer.answer(201, #"{"job_id":"k","original_job_id":"j"}"#, keepAlive: true)
        }
        let client = makeClient(server)
        _ = try await client.retryJob(id: "j")
        let before = try openFiles()
        for _ in 0..<50 { _ = try await client.retryJob(id: "j") }
        // The sessions close their connections in the background.
        let start = Date()
        while try openFiles() > before + 5, Date().timeIntervalSince(start) < 5 {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        XCTAssertLessThanOrEqual(try openFiles(), before + 5)
    }
    #endif

    func testTransportIsReleasedAfterItsRequest() async throws {
        let server = try startServer { _, _ in Self.accepted }
        weak var delegate: SessionDelegate?
        do {
            let transport = Transport(.ephemeral).unused()
            _ = try await transport.send(URLRequest(url: server.baseURL), limit: nil)
            delegate = transport.delegate
        }
        let start = Date()
        while delegate != nil, Date().timeIntervalSince(start) < 5 { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertNil(delegate)
    }

    func testCreationsKeepTheSessionConfiguration() async throws {
        let server = try startServer { _, _ in Self.accepted }
        let sessionConfiguration = URLSessionConfiguration.ephemeral
        sessionConfiguration.httpAdditionalHeaders = ["X-Caller": "kept"]
        let client = TornadoClient(apiKey: testAPIKey, configuration: TornadoConfiguration(baseURL: server.baseURL),
                                   sessionConfiguration: sessionConfiguration)
        for (line, call) in Self.unrepeatable {
            try await call(client)
            let request = try XCTUnwrap(server.requests.last)
            XCTAssertTrue(request.hasPrefix(line), request)
            XCTAssertTrue(request.contains("X-Caller: kept"), request)
        }
    }

    func testConfirmedCreationIsNeverSentAgain() async throws {
        // The connection drops in the body, then stays open without sending the rest of it.
        for connection in ["close", "keep-alive"] {
            for (line, call) in Self.unrepeatable where line.hasPrefix("POST") {
                let server = try startServer { rank, _ in
                    guard rank == 0 else { return Self.accepted }
                    return "HTTP/1.1 201 Created\r\nContent-Type: application/json\r\n"
                        + "Content-Length: 100\r\nConnection: \(connection)\r\n\r\n{"
                }
                let client = TornadoClient(apiKey: testAPIKey, configuration: TornadoConfiguration(
                    baseURL: server.baseURL, requestTimeout: 1,
                    retryPolicy: RetryPolicy(initialDelay: 0.01, retryJobCreationOnAmbiguousFailure: true)))
                do {
                    try await call(client)
                    XCTFail("Expected an error")
                } catch TornadoError.decoding(let failure) {
                    XCTAssertEqual(failure.statusCode, 201)
                    XCTAssertTrue(failure.description.contains("confirmed the creation, but the job ID was lost"), failure.description)
                } catch {
                    XCTFail("Unexpected error \(error)")
                }
                XCTAssertEqual(server.requests.count, 1, "\(line)\(connection)")
            }
        }
    }

    func testCancellationLostThenRefusedIsReportedAsDone() async throws {
        for (status, isCancelled) in [("Cancelled", true), ("Completed", false)] {
            let server = try startServer { rank, _ in
                switch rank {
                case 0: return ""
                case 1: return LocalServer.answer(400, #"{"error":"Job cannot be cancelled (already finished)"}"#)
                default: return LocalServer.answer(200, #"{"id":"j","url":"u","status":"\#(status)"}"#)
                }
            }
            do {
                let result = try await makeClient(server, maxRetries: 1).cancelJob(id: "j")
                XCTAssertTrue(isCancelled)
                XCTAssertEqual(result.jobID, "j")
                XCTAssertEqual(result.status, .cancelled)
            } catch {
                XCTAssertFalse(isCancelled, "\(error)")
                XCTAssertEqual((error as? TornadoError)?.apiError?.statusCode, 400, "\(error)")
            }
            XCTAssertEqual(server.requests.map { $0.prefix(12) }, ["DELETE /jobs", "DELETE /jobs", "GET /jobs/j "])
        }
    }

    func testFileDeletionLostThenRefusedReportsTheFirstFailure() async throws {
        let server = try startServer { rank, _ in
            rank == 0 ? "" : LocalServer.answer(400, #"{"error":"Job has no file to delete"}"#)
        }
        _ = await networkErrorCode { _ = try await makeClient(server, maxRetries: 1).deleteJobFile(id: "j") }
        XCTAssertEqual(server.requests.count, 2)
    }

    func testWaitStopsAReadInFlightAtItsDeadline() async throws {
        let server = try startServer { rank, _ in
            rank == 0 ? LocalServer.answer(200, #"{"id":"j","url":"u","status":"Pending"}"#) : nil
        }
        let start = Date()
        do {
            _ = try await makeClient(server, maxRetries: 3).waitForJob(id: "j", pollInterval: 0.1, timeout: 1.5)
            XCTFail("Expected an error")
        } catch TornadoError.jobWaitTimedOut(let last, _) {
            XCTAssertEqual(last.status, .pending)
        } catch {
            XCTFail("Unexpected error \(error)")
        }
        let elapsed = Date().timeIntervalSince(start)
        XCTAssertGreaterThan(elapsed, 1.4)
        XCTAssertLessThan(elapsed, 5)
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
