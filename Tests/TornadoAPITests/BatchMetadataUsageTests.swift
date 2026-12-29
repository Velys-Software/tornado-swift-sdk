import Foundation
import XCTest
@testable import TornadoAPI

final class BatchMetadataUsageTests: MockedTestCase {
    func testBulkReportsRejectedItems() async throws {
        MockURLProtocol.enqueue(.json(201, #"{"batch_id":"bulk-1","total_jobs":1,"job_ids":["a"],"rejected_jobs":[1]}"#))
        let result = try await makeClient().createBulkJobs(BulkJobRequest(
            jobs: ["https://www.youtube.com/watch?v=dQw4w9WgXcQ", "https://www.youtube.com/watch?v=9bZkp7q19f0"]
        ))
        XCTAssertEqual(result.rejectedJobs, [1])
    }

    func testBulkSendsItemsAndSharedOptions() async throws {
        MockURLProtocol.enqueue(.json(201, #"{"batch_id":"bulk-1","total_jobs":3,"job_ids":["a","b","c"]}"#))
        let result = try await makeClient().createBulkJobs(BulkJobRequest(
            jobs: [
                BulkJobItem(url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ", filename: "never-gonna-give-you-up"),
                "https://www.youtube.com/watch?v=9bZkp7q19f0",
            ],
            folder: "music-videos",
            format: .mp4,
            audioCodec: .aac,
            maxResolution: .p1080,
            webhookURL: "https://example.com/hook"
        ))

        XCTAssertEqual(result.batchID, "bulk-1")
        XCTAssertEqual(result.totalJobs, 3)
        XCTAssertEqual(result.jobIDs, ["a", "b", "c"])
        XCTAssertNil(result.rejectedJobs)

        let request = try XCTUnwrap(lastRequest)
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.url.path, "/jobs/bulk")
        let body = try XCTUnwrap(request.jsonBody)
        let jobs = try XCTUnwrap(body["jobs"] as? [[String: String]])
        XCTAssertEqual(jobs, [
            ["url": "https://www.youtube.com/watch?v=dQw4w9WgXcQ", "filename": "never-gonna-give-you-up"],
            ["url": "https://www.youtube.com/watch?v=9bZkp7q19f0"],
        ])
        XCTAssertEqual(body["folder"] as? String, "music-videos")
        XCTAssertEqual(body["audio_codec"] as? String, "aac")
        XCTAssertEqual(body["max_resolution"] as? String, "1080")
        XCTAssertEqual(body["webhook_url"] as? String, "https://example.com/hook")
        XCTAssertEqual(Set(body.keys), ["jobs", "folder", "format", "audio_codec", "max_resolution", "webhook_url"])
    }

    func testGetBatchAndProgress() async throws {
        MockURLProtocol.enqueue(.json(200, """
        {"id":"b1","show_url":"https://open.spotify.com/show/7iQXmUT7XGuZSzAMjoNWlX","status":"processing",
         "folder":"huberman-lab-2024","total_episodes":142,"completed_episodes":45,"failed_episodes":2,
         "episode_jobs":["uuid-1","uuid-2"]}
        """))
        let batch = try await makeClient().getBatch(id: "b1")

        XCTAssertEqual(lastRequest?.url.path, "/batch/b1")
        XCTAssertEqual(batch.status, .processing)
        XCTAssertNil(batch.skippedEpisodes)
        XCTAssertEqual(batch.processedEpisodes, 47)
        XCTAssertFalse(batch.isFinished)
        XCTAssertEqual(batch.episodeJobs, ["uuid-1", "uuid-2"])
    }

    func testRenameAndStartPausedBatch() async throws {
        MockURLProtocol.enqueue(
            .json(200, #"{"updated":1,"errors":["Job xyz does not belong to this batch"]}"#),
            .json(200, #"{"batch_id":"b1","started_jobs":142,"status":"processing"}"#)
        )
        let client = makeClient()

        let renamed = try await client.renameBatchJobs(id: "b1", renames: [
            BatchRename(jobID: "uuid-1", filename: "01 - Introduction"),
            BatchRename(jobID: "xyz", filename: "02"),
        ])
        XCTAssertEqual(renamed.updated, 1)
        XCTAssertEqual(renamed.errors, ["Job xyz does not belong to this batch"])
        let renameRequest = MockURLProtocol.requests[0]
        XCTAssertEqual(renameRequest.method, "PATCH")
        XCTAssertEqual(renameRequest.url.path, "/batch/b1/jobs")
        let renames = try XCTUnwrap(renameRequest.jsonBody?["renames"] as? [[String: String]])
        XCTAssertEqual(renames.first, ["job_id": "uuid-1", "filename": "01 - Introduction"])

        let started = try await client.startBatch(id: "b1")
        XCTAssertEqual(started.startedJobs, 142)
        XCTAssertEqual(started.status, .processing)
        XCTAssertEqual(MockURLProtocol.requests[1].method, "POST")
        XCTAssertEqual(MockURLProtocol.requests[1].url.path, "/batch/b1/start")
    }

    func testWaitForBatchStopsOnFinishedStatus() async throws {
        MockURLProtocol.enqueue(
            .json(200, #"{"id":"b","status":"processing","total_episodes":3,"completed_episodes":1,"failed_episodes":0,"skipped_episodes":0}"#),
            .json(200, #"{"id":"b","status":"finished","total_episodes":3,"completed_episodes":2,"failed_episodes":0,"skipped_episodes":1}"#)
        )
        let batch = try await makeClient().waitForBatch(id: "b", pollInterval: 10, timeout: 100)

        XCTAssertEqual(batch.status, .finished)
        XCTAssertEqual(batch.skippedEpisodes, 1)
        XCTAssertTrue(batch.isFinished)
        XCTAssertEqual(clock.sleeps, [10])
    }

    func testWaitForBatchThrowsAtDeadline() async throws {
        for _ in 0..<5 {
            MockURLProtocol.enqueue(.json(200, #"{"id":"b","status":"paused","total_episodes":3,"completed_episodes":0,"failed_episodes":0}"#))
        }
        let error = await captureError { try await self.makeClient().waitForBatch(id: "b", pollInterval: 10, timeout: 15) }
        guard case .batchWaitTimedOut(let last, _)? = error as? TornadoError else {
            return XCTFail("Unexpected error \(String(describing: error))")
        }
        XCTAssertEqual(last.status, .paused)
    }

    func testMetadata() async throws {
        MockURLProtocol.enqueue(.json(200, """
        {"title":"Rick Astley - Never Gonna Give You Up (Official Video)","duration":213.0,"width":1920,
         "height":1080,"extractor":"YouTube","uploader":"Rick Astley",
         "thumbnail":"https://i.ytimg.com/vi/dQw4w9WgXcQ/maxresdefault.jpg","description":"The official video",
         "view_count":1500000000,"like_count":15000000,"upload_date":"20091025","filesize_approx":null}
        """))
        let metadata = try await makeClient().getMetadata(url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ")

        XCTAssertEqual(lastRequest?.method, "POST")
        XCTAssertEqual(lastRequest?.url.path, "/metadata")
        XCTAssertEqual(lastRequest?.jsonBody as? [String: String], ["url": "https://www.youtube.com/watch?v=dQw4w9WgXcQ"])
        XCTAssertEqual(metadata.duration, 213)
        XCTAssertEqual(metadata.viewCount, 1_500_000_000)
        XCTAssertEqual(metadata.contentDescription, "The official video")
        XCTAssertNil(metadata.filesizeApprox)
    }

    func testIsShort() async throws {
        MockURLProtocol.enqueue(.json(200, #"{"is_short":false,"video_type":"live","width":null,"height":null,"aspect_ratio":null,"duration_seconds":0}"#))
        let result = try await makeClient().isShort(url: "https://www.youtube.com/live/abc123")

        XCTAssertEqual(lastRequest?.url.path, "/is-short")
        XCTAssertFalse(result.isShort)
        XCTAssertEqual(result.videoType, .live)
        XCTAssertNil(result.width)
        XCTAssertEqual(result.durationSeconds, 0)
    }

    func testSpotifyShowHasVideo() async throws {
        MockURLProtocol.enqueue(.json(200, """
        {"show_id":"11VjrLJfoiNvgjjqov4RWh","has_video":true,"episodes_scanned":100,"total_episodes":100,
         "determinate":true,"cached":false}
        """))
        let result = try await makeClient().spotifyShowHasVideo(showID: "11VjrLJfoiNvgjjqov4RWh")

        XCTAssertEqual(lastRequest?.method, "GET")
        XCTAssertEqual(lastRequest?.url.path, "/spotify/show/11VjrLJfoiNvgjjqov4RWh/hasVideo")
        XCTAssertTrue(result.hasVideo)
        XCTAssertTrue(result.determinate)
        XCTAssertEqual(result.cached, false)
    }

    func testUsageWithLimitsAndBilling() async throws {
        MockURLProtocol.enqueue(.json(200, """
        {"client_name":"Limited Key","usage_count":100,"storage_usage_gb":5.0,"storage_reserved_gb":0.0,
         "storage_effective_usage_gb":5.0,"billing_period_start":1704067200,"billing_period_end":1706745600,
         "current_period_usage_gb":12,"max_resolution_limit":"1080","max_duration_limit_seconds":600,
         "max_filesize_limit_bytes":524288000,"max_filesize_limit_mb":500.0}
        """))
        let usage = try await makeClient().getUsage()

        XCTAssertEqual(lastRequest?.url.path, "/usage")
        XCTAssertEqual(usage.clientName, "Limited Key")
        XCTAssertEqual(usage.usageCount, 100)
        XCTAssertEqual(usage.storageUsageGB, 5)
        XCTAssertEqual(usage.billingPeriodEnd, 1_706_745_600)
        XCTAssertEqual(usage.currentPeriodUsageGB, 12)
        XCTAssertEqual(usage.maxResolutionLimit, "1080")
        XCTAssertEqual(usage.maxFilesizeLimitMB, 500)
        XCTAssertNil(usage.storageLimitGB)
        XCTAssertNil(usage.note)
    }
}
