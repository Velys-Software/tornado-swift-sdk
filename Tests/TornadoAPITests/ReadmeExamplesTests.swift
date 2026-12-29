import Foundation
import XCTest
import TornadoAPI

/// The README examples, compiled with the test target so that they stay valid.
final class ReadmeExamplesTests: MockedTestCase {
    private func readme() throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
    }

    func testReadmeExamplesAreTheOnesOfThisFile() throws {
        func lines(_ text: String) -> String {
            text.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { !$0.isEmpty && !$0.hasPrefix("import ") }.joined(separator: "\n")
        }
        let source = lines(try String(contentsOfFile: #filePath, encoding: .utf8))
        let blocks = try readme().components(separatedBy: "```swift\n").dropFirst()
            .map { $0.components(separatedBy: "```")[0] }
            .filter { !$0.contains(".package(url:") }
        XCTAssertFalse(blocks.isEmpty)
        for block in blocks { XCTAssertTrue(source.contains(lines(block)), block) }
    }

    func testReadmeInstallsThisVersion() throws {
        let text = try readme()
        let pattern = try NSRegularExpression(pattern: #"\b\d+\.\d+\.\d+\b"#)
        let versions = pattern.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text).map { String(text[$0]) } }
        XCTAssertEqual(versions, [TornadoClient.version])
    }

    func testOtherOperationsWhenSomeOrAllItemsAreRejected() async throws {
        let rest = [
            StubResponse.json(200, #"{"title":"t"}"#),
            .json(200, #"{"is_short":true,"video_type":"short"}"#),
            .json(200, #"{"show_id":"s","has_video":true,"determinate":true}"#),
            .json(200, #"{"client_name":"c","usage_count":1,"storage_usage_gb":0}"#),
        ]
        for (accepted, rejected) in [("", "0,1"), (#""a""#, "1")] {
            MockURLProtocol.reset()
            let total = accepted.isEmpty ? 0 : 1
            let bulk = #"{"batch_id":"b","total_jobs":\#(total),"job_ids":[\#(accepted)],"rejected_jobs":[\#(rejected)]}"#
            MockURLProtocol.enqueue(.json(201, bulk), .json(201, bulk), .json(200, #"{"jobs":[],"total":0,"limit":50,"offset":0}"#))
            if !accepted.isEmpty { MockURLProtocol.enqueue(.json(200, #"{"job_id":"a","status":"cancelled"}"#)) }
            rest.forEach { MockURLProtocol.enqueue($0) }

            try await otherOperations(tornado: makeClient())

            let again = MockURLProtocol.requests[1].jsonBody?["jobs"] as? [[String: String]]
            XCTAssertEqual(again?.count, accepted.isEmpty ? 2 : 1)
            XCTAssertEqual(again?.last, ["url": "https://www.youtube.com/watch?v=VIDEO_ID_3", "filename": "clip-2"])
        }
    }

    func testExamplesCompile() {
        _ = quickStartAndWait
        _ = errorsAndRetries
        _ = handleTornadoWebhook
        _ = perJobWebhook
    }

    private func quickStartAndWait() async throws {
        let tornado = TornadoClient(apiKey: ProcessInfo.processInfo.environment["TORNADO_API_KEY"] ?? "")

        let result = try await tornado.createJob(CreateJobRequest(
            url: "https://www.youtube.com/watch?v=VIDEO_ID",
            format: .mp4,
            maxResolution: .p1080
        ))
        print("Job:", result.jobID ?? "batch \(result.batch?.batchID ?? "?")")

        guard let jobID = result.jobID else { return }

        do {
            let job = try await tornado.waitForJob(id: jobID, pollInterval: 3, timeout: 900)
            switch job.status {
            case .completed:
                print("Delivered:", job.s3URL ?? "-")      // use the URL unchanged, query string included
            case .warning where job.failureKind == .ageRestricted:
                print("Age-restricted: outcome recorded, not retried")
            case .failed, .warning, .skipped:
                print("No file:", job.failureKind?.rawValue ?? "-", job.error ?? "")
            default:
                print("Ended with status", job.status)
            }
        } catch TornadoError.jobWaitTimedOut(let last, _) {
            print("Still \(last.status) (\(last.step ?? "-")); poll again later")
        }
    }

    private func otherOperations(tornado: TornadoClient) async throws {
        // Up to 100 jobs sharing the same options
        let request = BulkJobRequest(
            jobs: ["https://www.youtube.com/watch?v=VIDEO_ID_2",
                   BulkJobItem(url: "https://www.youtube.com/watch?v=VIDEO_ID_3", filename: "clip-2")],
            folder: "audio", format: .m4a, audioOnly: true
        )
        let bulk = try await tornado.createBulkJobs(request)
        for jobID in bulk.jobIDs { print("Created:", jobID) }

        // Positions in `jobs` of the items that could not be queued: send only those again
        let rejected = bulk.rejectedJobs ?? []
        if !rejected.isEmpty {
            var again = request
            again.jobs = request.jobs.enumerated().filter { rejected.contains($0.offset) }.map(\.element)
            let second = try await tornado.createBulkJobs(again)
            print("Created:", second.jobIDs, "Still rejected:", second.rejectedJobs ?? [])
        }

        let page = try await tornado.listJobs(limit: 50, status: .failed)
        if let failed = page.jobs.first {
            let retried = try await tornado.retryJob(id: failed.id)  // creates a new job
            print("Retried as:", retried.jobID)
        }
        if let jobID = bulk.jobIDs.first {
            let cancelled = try await tornado.cancelJob(id: jobID)  // .cancelled or .cancelling
            print(cancelled.status)
        }

        let metadata = try await tornado.getMetadata(url: "https://www.youtube.com/watch?v=VIDEO_ID")
        let short = try await tornado.isShort(url: "https://www.youtube.com/shorts/SHORT_ID")
        let show = try await tornado.spotifyShowHasVideo(showID: "11VjrLJfoiNvgjjqov4RWh")
        let usage = try await tornado.getUsage()
        _ = (metadata, short, show, usage)

        _ = CreateJobRequest(url: "u", storage: .s3(S3Storage(endpoint: "e", bucket: "b", region: "r",
                                                               accessKey: "a", secretKey: "s")))
        _ = CreateJobRequest(url: "u", storageProvider: .gcs)
    }

    private func errorsAndRetries(key: String) async throws {
        let tornado = TornadoClient(apiKey: key, configuration: TornadoConfiguration(
            requestTimeout: 30,
            retryPolicy: RetryPolicy(maxRetries: 5, maxDelay: 30)
        ))
        do {
            _ = try await tornado.getUsage()
        } catch TornadoError.api(let error) {
            // HTTP status, stable code when the API sends one (e.g. "budget_paused"), message
            print(error.statusCode, error.code ?? "-", error.message)
            if let billingURL = error.body?["billing_url"]?.stringValue { print(billingURL) }
        } catch TornadoError.network(let urlError) {
            print("No response:", urlError.code)
        }
    }

    func testWebhookExampleAcceptsLowercaseHeaderNames() {
        setenv("TORNADO_WEBHOOK_KEY", "whk_saved_key", 1)
        defer { unsetenv("TORNADO_WEBHOOK_KEY") }
        let body = Data(#"{"event":"job.completed","delivery_id":"d-1","data":{"job_id":"j-1"}}"#.utf8)
        for name in ["X-Tornado-Webhook-Key", "x-tornado-webhook-key"] {
            XCTAssertEqual(handleTornadoWebhook(headers: [name: "whk_saved_key"], body: body), 200, name)
        }
        XCTAssertEqual(handleTornadoWebhook(headers: ["x-tornado-webhook-key": "other"], body: body), 401)
    }

    /// Returns the HTTP status to answer with.
    func handleTornadoWebhook(headers: [String: String], body: Data) -> Int {
        // Organization endpoint (Dashboard › Webhooks) in "Simple key" mode:
        // compare the X-Tornado-Webhook-Key header with the key saved at creation.
        let expected = ProcessInfo.processInfo.environment["TORNADO_WEBHOOK_KEY"] ?? ""
        guard TornadoWebhook.isValidKey(in: headers, expected: expected) else { return 401 }
        guard let event = try? TornadoWebhook.decodeOrganizationEvent(body) else { return 400 }
        // Deduplicate event.deliveryID before acting.
        print(event.event, event.jobID ?? "-")
        return 200
    }

    private func perJobWebhook(headers: [String: String], body: Data, signingSecret: Data) throws {
        switch try TornadoWebhook.decodeEvent(body) {
        case .jobCompleted(let done): print("Delivered", done.jobID, done.s3URL ?? "-")
        case .jobFailed(let failure), .jobWarning(let failure): print(failure.failureKind?.rawValue ?? "-", failure.error ?? "")
        case .jobSkipped(let skipped): print("Skipped:", skipped.reason ?? "")
        case .batchCompleted(let batch): print("Batch", batch.batchID, batch.status)
        default: break
        }

        #if canImport(CryptoKit)
        try TornadoWebhook.verifySignature(
            payload: body,
            headers: headers,
            secret: signingSecret,                 // Data
            tolerance: 300,                        // your replay window, in seconds
            hmac: .sha256,                         // per your signing contract
            signedContent: { timestamp, payload in /* bytes defined by your signing contract */ payload }
        )
        #endif
    }
}
