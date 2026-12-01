import Foundation
import XCTest
import TornadoAPI

/// The README examples, compiled with the test target so that they stay valid.
/// They are not executed: they would need a real API key.
final class ReadmeExamplesTests: XCTestCase {
    func testExamplesCompile() {
        _ = quickStartAndWait
        _ = otherOperations
        _ = errorsAndRetries
        _ = handleTornadoWebhook
        _ = perJobWebhook
    }

    private func quickStartAndWait() async throws {
        let tornado = TornadoClient(apiKey: ProcessInfo.processInfo.environment["TORNADO_API_KEY"] ?? "")

        let result = try await tornado.createJob(CreateJobRequest(
            url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            format: .mp4,
            maxResolution: .p1080
        ))
        print("Job:", result.jobID ?? "batch \(result.batch?.batchID ?? "?")")

        guard let jobID = result.jobID else { return }

        do {
            let job = try await tornado.waitForJob(id: jobID, pollInterval: 3, timeout: 900)
            switch job.status {
            case .completed:
                print("Delivered:", job.s3URL ?? "-")
            case .warning where job.failureKind == .ageRestricted:
                print("Needs the cookies of an age-verified account")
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
        let bulk = try await tornado.createBulkJobs(BulkJobRequest(
            jobs: ["https://www.youtube.com/watch?v=9bZkp7q19f0",
                   BulkJobItem(url: "https://www.youtube.com/watch?v=kJQP7kiw5Fk", filename: "clip-2")],
            folder: "music", format: .m4a, audioOnly: true
        ))

        let page = try await tornado.listJobs(limit: 50, status: .failed)
        let retried = try await tornado.retryJob(id: page.jobs[0].id)
        let cancelled = try await tornado.cancelJob(id: bulk.jobIDs[0])

        let metadata = try await tornado.getMetadata(url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
        let short = try await tornado.isShort(url: "https://www.youtube.com/shorts/SXHMnicI6Pg")
        let show = try await tornado.spotifyShowHasVideo(showID: "11VjrLJfoiNvgjjqov4RWh")
        let usage = try await tornado.getUsage()
        _ = (retried, cancelled, metadata, short, show, usage)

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
            print(error.statusCode, error.code ?? "-", error.message)
            if let billingURL = error.body?["billing_url"]?.stringValue { print(billingURL) }
        } catch TornadoError.network(let urlError) {
            print("No response:", urlError.code)
        }
    }

    private func handleTornadoWebhook(headers: [String: String], body: Data) -> Int {
        let expected = ProcessInfo.processInfo.environment["TORNADO_WEBHOOK_KEY"] ?? ""
        guard TornadoWebhook.isValidKey(headers[TornadoWebhook.keyHeaderName], expected: expected) else {
            return 401
        }
        guard let event = try? TornadoWebhook.decodeOrganizationEvent(body) else { return 400 }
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
            header: headers[TornadoWebhook.signatureHeaderName],
            secret: signingSecret,
            tolerance: 300,
            hmac: .sha256,
            signedContent: { _, payload in payload }
        )
        #endif
    }
}
