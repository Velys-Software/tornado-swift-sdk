import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import TornadoAPI

final class ErrorsAndRetriesTests: MockedTestCase {
    private func apiError(_ error: Error?, file: StaticString = #filePath, line: UInt = #line) -> TornadoAPIError? {
        guard let apiError = (error as? TornadoError)?.apiError else {
            XCTFail("Expected TornadoError.api, got \(String(describing: error))", file: file, line: line)
            return nil
        }
        return apiError
    }

    // MARK: Error bodies

    func testStableCodeMessageAndExtraFields() async throws {
        MockURLProtocol.enqueue(.json(403, """
        {"error":"budget_paused","message":"Monthly budget reached.","billing_url":"https://dash.tornadoapi.io/dashboard/billing"}
        """))
        let error = apiError(await captureError { try await self.makeClient().getUsage() })

        XCTAssertEqual(error?.statusCode, 403)
        XCTAssertEqual(error?.code, "budget_paused")
        XCTAssertEqual(error?.message, "Monthly budget reached.")
        XCTAssertEqual(error?.body?["billing_url"]?.stringValue, "https://dash.tornadoapi.io/dashboard/billing")
        XCTAssertEqual(error?.method, "GET")
        XCTAssertEqual(error?.path, "/usage")
        XCTAssertFalse(error?.isRetryable ?? true)
        XCTAssertEqual(MockURLProtocol.requests.count, 1)
    }

    func testSentenceErrorHasNoCode() async throws {
        MockURLProtocol.enqueue(.json(400, #"{"error":"Invalid resolution '4k'. Valid options: [\"best\"]"}"#))
        let error = apiError(await captureError { try await self.makeClient().createJob(url: "https://youtu.be/x") })

        XCTAssertEqual(error?.statusCode, 400)
        XCTAssertNil(error?.code)
        XCTAssertEqual(error?.errorField, "Invalid resolution '4k'. Valid options: [\"best\"]")
        XCTAssertEqual(error?.message, "Invalid resolution '4k'. Valid options: [\"best\"]")
    }

    func testEmptyBodyAndPlainTextAndNullBodies() async throws {
        MockURLProtocol.enqueue(
            .text(401, ""),
            .text(422, "Failed to deserialize the JSON body into the target type: missing field `url`"),
            .json(404, "null")
        )
        let client = makeClient()

        let unauthorized = apiError(await captureError { try await client.getUsage() })
        XCTAssertEqual(unauthorized?.statusCode, 401)
        XCTAssertNil(unauthorized?.code)
        XCTAssertNil(unauthorized?.rawBody)
        XCTAssertTrue(unauthorized?.message.hasPrefix("HTTP 401") ?? false)

        let unprocessable = apiError(await captureError { try await client.getMetadata(url: "x") })
        XCTAssertEqual(unprocessable?.statusCode, 422)
        XCTAssertEqual(unprocessable?.message, "Failed to deserialize the JSON body into the target type: missing field `url`")
        XCTAssertNil(unprocessable?.body)

        let notFound = apiError(await captureError { try await client.getJob(id: "missing") })
        XCTAssertEqual(notFound?.statusCode, 404)
        XCTAssertTrue(notFound?.message.hasPrefix("HTTP 404") ?? false)
    }

    func testDecodingFailureOnUnexpectedSuccessBody() async throws {
        MockURLProtocol.enqueue(.json(200, #"{"unexpected":true}"#))
        let error = await captureError { try await self.makeClient().getJob(id: "j") }
        guard case .decoding(let failure)? = error as? TornadoError else {
            return XCTFail("Unexpected error \(String(describing: error))")
        }
        XCTAssertEqual(failure.expectedType, "Job")
        XCTAssertEqual(failure.statusCode, 200)
        XCTAssertEqual(failure.path, "/jobs/j")
    }

    // MARK: Retries

    func testRateLimitWaitsForRetryAfterHeader() async throws {
        MockURLProtocol.enqueue(
            .json(429, #"{"error":"rate_limit_exceeded","message":"Too many requests","retry_after":1}"#,
                  headers: ["Retry-After": "1"]),
            .json(200, #"{"client_name":"c","usage_count":1,"storage_usage_gb":0.5}"#)
        )
        let usage = try await makeClient().getUsage()

        XCTAssertEqual(usage.usageCount, 1)
        XCTAssertEqual(MockURLProtocol.requests.count, 2)
        XCTAssertEqual(clock.sleeps, [1])
    }

    func testRetryAfterFromJSONBodyWhenHeaderIsMissing() async throws {
        MockURLProtocol.enqueue(
            .json(503, #"{"error":"Service is draining, try another node","retry_after":30}"#),
            .json(201, #"{"job_id":"j1"}"#)
        )
        // The API refuses with 503 and retry advice before it creates anything.
        let result = try await makeClient().createJob(url: "https://youtu.be/x")

        XCTAssertEqual(result.jobID, "j1")
        XCTAssertEqual(clock.sleeps, [30])
    }

    func testJobCreationIsNotRetriedWhenAGatewayAsksForARetry() async throws {
        for status in [500, 502, 504, 520] {
            MockURLProtocol.reset()
            MockURLProtocol.enqueue(
                .json(status, #"{"error":"gateway"}"#, headers: ["Retry-After": "1"]),
                .json(201, #"{"job_id":"duplicate"}"#)
            )
            let error = await captureError { try await self.makeClient().createJob(url: "https://youtu.be/x") }

            XCTAssertEqual((error as? TornadoError)?.apiError?.statusCode, status)
            XCTAssertEqual(MockURLProtocol.requests.count, 1)
        }
    }

    func testHTTPDateRetryAfter() {
        let now = Date(timeIntervalSince1970: 1_700_000_000)
        let header = "Tue, 14 Nov 2023 22:13:30 GMT" // now + 10 s
        XCTAssertEqual(RetryAfter.parse(header, now: now), 10)
        XCTAssertEqual(RetryAfter.parse("2", now: now), 2)
        XCTAssertEqual(RetryAfter.parse("-5", now: now), 0)
        XCTAssertNil(RetryAfter.parse("soon", now: now))
    }

    func testServerErrorsBackOffExponentiallyThenSucceed() async throws {
        MockURLProtocol.enqueue(
            .json(500, #"{"error":"internal_error"}"#),
            .json(502, #"{"error":"Unable to determine video dimensions from YouTube, please retry"}"#),
            .text(504, "upstream timeout"),
            .json(200, #"{"is_short":true,"video_type":"short","width":1080,"height":1920,"aspect_ratio":1.778,"duration_seconds":33}"#)
        )
        let result = try await makeClient().isShort(url: "https://www.youtube.com/shorts/SXHMnicI6Pg")

        XCTAssertTrue(result.isShort)
        XCTAssertEqual(MockURLProtocol.requests.count, 4)
        XCTAssertEqual(clock.sleeps, [0.5, 1, 2])
    }

    func testGivesUpAfterMaxRetries() async throws {
        for _ in 0..<5 { MockURLProtocol.enqueue(.json(503, #"{"error":"billing_status_unavailable"}"#)) }
        let error = apiError(await captureError {
            try await self.makeClient(retryPolicy: RetryPolicy(maxRetries: 2, jitter: false)).getJob(id: "j")
        })

        XCTAssertEqual(error?.statusCode, 503)
        XCTAssertEqual(error?.code, "billing_status_unavailable")
        XCTAssertEqual(MockURLProtocol.requests.count, 3)
        XCTAssertEqual(clock.sleeps, [0.5, 1])
    }

    func testBackoffIsCappedByMaxDelay() {
        let policy = RetryPolicy(initialDelay: 1, multiplier: 10, maxDelay: 5, jitter: false)
        XCTAssertEqual((0..<3).map { policy.backoff(attempt: $0) }, [1, 5, 5])
        let jittered = RetryPolicy(initialDelay: 4, jitter: true)
        for _ in 0..<50 { XCTAssertTrue((2...4).contains(jittered.backoff(attempt: 0))) }
    }

    func testClientErrorsAreNotRetried() async throws {
        MockURLProtocol.enqueue(.json(400, #"{"error":"No jobs provided"}"#))
        _ = await captureError { try await self.makeClient().createBulkJobs(BulkJobRequest(jobs: [])) }
        XCTAssertEqual(MockURLProtocol.requests.count, 1)
        XCTAssertTrue(clock.sleeps.isEmpty)
    }

    func testJobCreationIsNotRetriedOnServerErrorWithoutAdvice() async throws {
        MockURLProtocol.enqueue(.json(500, #"{"error":"Internal server error"}"#), .json(201, #"{"job_id":"dup"}"#))
        let error = apiError(await captureError { try await self.makeClient().retryJob(id: "j") })

        XCTAssertEqual(error?.statusCode, 500)
        XCTAssertEqual(MockURLProtocol.requests.count, 1)
    }

    func testJobCreationRetryCanBeEnabled() async throws {
        MockURLProtocol.enqueue(.json(500, #"{"error":"Internal server error"}"#), .json(201, #"{"job_id":"j2"}"#))
        let client = makeClient(retryPolicy: RetryPolicy(jitter: false, retryJobCreationOnAmbiguousFailure: true))
        let result = try await client.createJob(url: "https://youtu.be/x")

        XCTAssertEqual(result.jobID, "j2")
        XCTAssertEqual(clock.sleeps, [0.5])
    }

    func testJobCreationIsRetriedOnRateLimit() async throws {
        MockURLProtocol.enqueue(
            .json(429, #"{"error":"Server is at capacity, please retry later","queue_depth":5000,"retry_after":30}"#,
                  headers: ["Retry-After": "30"]),
            .json(201, #"{"batch_id":"b","total_jobs":1,"job_ids":["a"]}"#)
        )
        let result = try await makeClient().createBulkJobs(BulkJobRequest(jobs: ["https://youtu.be/x"]))
        XCTAssertEqual(result.jobIDs, ["a"])
        XCTAssertEqual(clock.sleeps, [30])
    }

    func testRetryAfterLongerThanMaxDelayIsReturnedToTheCaller() async throws {
        MockURLProtocol.enqueue(.json(429, #"{"error":"rate_limit_exceeded"}"#, headers: ["Retry-After": "3600"]))
        let error = apiError(await captureError { try await self.makeClient().getUsage() })

        XCTAssertEqual(error?.statusCode, 429)
        XCTAssertEqual(error?.retryAfter, 3600)
        XCTAssertEqual(MockURLProtocol.requests.count, 1)
        XCTAssertTrue(clock.sleeps.isEmpty)
    }

    func testRetriesCanBeDisabled() async throws {
        MockURLProtocol.enqueue(.json(503, #"{"error":"rate_limiter_unavailable"}"#, headers: ["Retry-After": "1"]))
        _ = await captureError { try await self.makeClient(retryPolicy: .none).getUsage() }
        XCTAssertEqual(MockURLProtocol.requests.count, 1)
    }

    func testConnectionFailuresAreRetried() async throws {
        MockURLProtocol.enqueue(
            .failure(URLError(.cannotConnectToHost)),
            .failure(URLError(.timedOut)),
            .json(200, #"{"client_name":"c","usage_count":0,"storage_usage_gb":0}"#)
        )
        _ = try await makeClient().getUsage()
        XCTAssertEqual(MockURLProtocol.requests.count, 3)
        XCTAssertEqual(clock.sleeps, [0.5, 1])
    }

    func testTimeoutIsNotRetriedForJobCreation() async throws {
        MockURLProtocol.enqueue(.failure(URLError(.timedOut)), .json(201, #"{"job_id":"dup"}"#))
        let error = await captureError { try await self.makeClient().createJob(url: "https://youtu.be/x") }

        guard case .network(let urlError)? = error as? TornadoError else {
            return XCTFail("Unexpected error \(String(describing: error))")
        }
        XCTAssertEqual(urlError.code, .timedOut)
        XCTAssertEqual(MockURLProtocol.requests.count, 1)
    }

    // MARK: Uncertain first attempt

    func testRepeatedCancellationIsCheckedAfterAServerError() async throws {
        MockURLProtocol.enqueue(
            .json(502, "{}"),
            .json(400, #"{"error":"Job cannot be cancelled (already finished)"}"#),
            .json(200, #"{"id":"j","url":"u","status":"Cancelled"}"#)
        )
        let result = try await makeClient().cancelJob(id: "j")
        XCTAssertEqual(result.status, .cancelled)
    }

    func testRefusedCancellationIsReportedWhenNoEarlierAttemptReachedTheAPI() async throws {
        for harmless in [StubResponse.failure(URLError(.cannotConnectToHost)), .json(429, "{}")] {
            MockURLProtocol.reset()
            MockURLProtocol.enqueue(harmless, .json(400, #"{"error":"Job cannot be cancelled (already finished)"}"#))
            let error = apiError(await captureError { try await self.makeClient().cancelJob(id: "j") })
            XCTAssertEqual(error?.statusCode, 400)
            XCTAssertEqual(MockURLProtocol.requests.count, 2)
        }
    }

    func testRefusedFileDeletionAfterAServerErrorReportsTheServerError() async throws {
        MockURLProtocol.enqueue(.json(500, #"{"error":"first"}"#), .json(400, #"{"error":"Job has no file to delete"}"#))
        let error = apiError(await captureError { try await self.makeClient().deleteJobFile(id: "j") })
        XCTAssertEqual(error?.message, "first")
    }

    func testUnreadableCreationSaysThatTheJobExists() async throws {
        MockURLProtocol.enqueue(.json(201, #"{"job_id":"#))
        let error = await captureError { try await self.makeClient().createJob(url: "https://youtu.be/x") }
        XCTAssertTrue("\(error!)".contains("confirmed the creation, but the job ID was lost"), "\(error!)")
    }

    // MARK: Deadline of a wait

    func testRetriesDoNotPassTheDeadlineOfAWait() async throws {
        let refusal = StubResponse.json(503, #"{"error":"draining","retry_after":30}"#)
        MockURLProtocol.enqueue(refusal, refusal, refusal)
        let start = clock.environment.now()
        let error = await captureError { try await self.makeClient().waitForJob(id: "j", timeout: 40) }

        XCTAssertLessThanOrEqual(clock.environment.now() - start, 40)
        guard case .network(let urlError)? = error as? TornadoError else {
            return XCTFail("Unexpected error \(String(describing: error))")
        }
        XCTAssertEqual(urlError.code, .timedOut)
        let cause = (urlError as NSError).userInfo[NSUnderlyingErrorKey] as? TornadoError
        XCTAssertEqual(cause?.apiError?.statusCode, 503)
    }

    func testDeadlineReachedDuringRetriesKeepsTheLastStatus() async throws {
        let refusal = StubResponse.json(503, #"{"error":"draining","retry_after":30}"#)
        MockURLProtocol.enqueue(
            .json(200, #"{"id":"b","status":"processing","total_episodes":3,"completed_episodes":1,"failed_episodes":0}"#),
            refusal, refusal, refusal)
        let start = clock.environment.now()
        let error = await captureError { try await self.makeClient().waitForBatch(id: "b", pollInterval: 5, timeout: 40) }

        XCTAssertLessThanOrEqual(clock.environment.now() - start, 40)
        guard case .batchWaitTimedOut(let last, 40)? = error as? TornadoError else {
            return XCTFail("Unexpected error \(String(describing: error))")
        }
        XCTAssertEqual(last.completedEpisodes, 1)
    }

    func testNumbersOutsideTheIntegerRangeAreNotConverted() throws {
        let values = try JSONDecoder().decode([JSONValue].self, from: Data(
            "[9223372036854775807,1e300,-1e300,-9223372036854775808,1.5,429]".utf8))
        XCTAssertEqual(values.map(\.intValue), [nil, nil, nil, Int.min, nil, 429])

        let batch = try JSONDecoder().decode(Batch.self, from: Data("""
        {"id":"b","status":"processing","total_episodes":3,"completed_episodes":9223372036854775807,
         "failed_episodes":1,"skipped_episodes":1}
        """.utf8))
        XCTAssertEqual(batch.processedEpisodes, .max)
        XCTAssertTrue(batch.isFinished)
    }

    func testVeryLongWaitCanBeCancelled() async throws {
        for seconds in [1e11, TimeInterval.infinity] {
            let task = Task { try await ClientEnvironment.live.sleep(seconds) }
            try await Task.sleep(nanoseconds: 50_000_000)
            task.cancel()
            do {
                try await task.value
                XCTFail("Expected cancellation")
            } catch {
                XCTAssertTrue(error is CancellationError, "\(error)")
            }
        }
    }

    func testTaskCancellationStopsWaiting() async throws {
        for _ in 0..<3 { MockURLProtocol.enqueue(.json(200, #"{"id":"j","url":"u","status":"Pending"}"#)) }
        let client = TornadoClient(
            apiKey: testAPIKey,
            configuration: TornadoConfiguration(baseURL: URL(string: "https://api.test.invalid")!),
            sessionConfiguration: {
                let configuration = URLSessionConfiguration.ephemeral
                configuration.protocolClasses = [MockURLProtocol.self]
                return configuration
            }(),
            environment: .live
        )
        let task = Task { try await client.waitForJob(id: "j", pollInterval: 30, timeout: 600) }
        try await Task.sleep(nanoseconds: 200_000_000)
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError, "\(error)")
        }
    }
}
