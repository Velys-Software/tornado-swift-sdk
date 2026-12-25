import Foundation
import XCTest
@testable import TornadoAPI

final class JobsTests: MockedTestCase {
    func testCreateJobSendsKeyUserAgentAndSnakeCaseBody() async throws {
        MockURLProtocol.enqueue(.json(201, #"{"job_id":"550e8400-e29b-41d4-a716-446655440000"}"#))
        let client = makeClient()

        let result = try await client.createJob(CreateJobRequest(
            url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            format: .mp4,
            videoCodec: .h264,
            audioBitrate: "192k",
            videoQuality: 20,
            filename: "my-video",
            webhookURL: "https://example.com/hook",
            audioOnly: false,
            maxResolution: .p1080,
            storageProvider: .gcs
        ))

        XCTAssertEqual(result, .job(id: "550e8400-e29b-41d4-a716-446655440000"))
        XCTAssertEqual(result.jobID, "550e8400-e29b-41d4-a716-446655440000")

        let request = try XCTUnwrap(lastRequest)
        XCTAssertEqual(request.method, "POST")
        XCTAssertEqual(request.url.absoluteString, "https://api.test.invalid/jobs")
        XCTAssertEqual(request.header("x-api-key"), testAPIKey)
        XCTAssertEqual(request.header("User-Agent"), "tornado-sdk-swift/\(TornadoClient.version)")
        XCTAssertEqual(request.header("Content-Type"), "application/json")

        let body = try XCTUnwrap(request.jsonBody)
        XCTAssertEqual(body["url"] as? String, "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
        XCTAssertEqual(body["format"] as? String, "mp4")
        XCTAssertEqual(body["video_codec"] as? String, "h264")
        XCTAssertEqual(body["audio_bitrate"] as? String, "192k")
        XCTAssertEqual(body["video_quality"] as? Int, 20)
        XCTAssertEqual(body["filename"] as? String, "my-video")
        XCTAssertEqual(body["webhook_url"] as? String, "https://example.com/hook")
        XCTAssertEqual(body["audio_only"] as? Bool, false)
        XCTAssertEqual(body["max_resolution"] as? String, "1080")
        XCTAssertEqual(body["storage_provider"] as? String, "gcs")
        // Unset options are omitted so that the server defaults apply.
        XCTAssertEqual(Set(body.keys), ["url", "format", "video_codec", "audio_bitrate", "video_quality",
                                        "filename", "webhook_url", "audio_only", "max_resolution", "storage_provider"])
    }

    func testCreateJobEncodesClipsInlineStorageAndCookies() async throws {
        MockURLProtocol.enqueue(.json(201, #"{"job_id":"j1"}"#))
        let client = makeClient()

        _ = try await client.createJob(CreateJobRequest(
            url: "https://www.youtube.com/watch?v=VIDEO_ID",
            clips: [ClipRange(start: "00:00:10", end: "00:00:20"), ClipRange(start: "90", end: "120")],
            storage: .s3(S3Storage(endpoint: "https://s3.us-east-1.amazonaws.com", bucket: "my-videos",
                                   region: "us-east-1", accessKey: "AKIAEXAMPLE", secretKey: "s3-secret",
                                   folderPrefix: "downloads/")),
            cookies: "# Netscape HTTP Cookie File"
        ))

        let body = try XCTUnwrap(lastRequest?.jsonBody)
        let clips = try XCTUnwrap(body["clips"] as? [[String: String]])
        XCTAssertEqual(clips, [["clip_start": "00:00:10", "clip_end": "00:00:20"],
                               ["clip_start": "90", "clip_end": "120"]])
        let storage = try XCTUnwrap(body["storage"] as? [String: String])
        XCTAssertEqual(storage, [
            "provider": "s3", "endpoint": "https://s3.us-east-1.amazonaws.com", "bucket": "my-videos",
            "region": "us-east-1", "access_key": "AKIAEXAMPLE", "secret_key": "s3-secret",
            "folder_prefix": "downloads/",
        ])
        XCTAssertEqual(body["cookies"] as? String, "# Netscape HTTP Cookie File")
    }

    func testInlineStorageProvidersUseDocumentedFields() throws {
        func encoded(_ storage: InlineStorage) throws -> [String: String] {
            let data = try JSONEncoder().encode(storage)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: String])
        }
        XCTAssertEqual(try encoded(.blob(AzureBlobStorage(accountName: "acct", container: "c", sasToken: "sas"))),
                       ["provider": "blob", "account_name": "acct", "container": "c", "sas_token": "sas"])
        XCTAssertEqual(try encoded(.gcs(GCSStorage(projectID: "p", bucket: "b", serviceAccountJSON: "{}", baseFolder: "videos"))),
                       ["provider": "gcs", "project_id": "p", "bucket": "b", "service_account_json": "{}", "base_folder": "videos"])
        XCTAssertEqual(try encoded(.oss(OSSStorage(endpoint: "https://oss", bucket: "b", accessKeyID: "id", accessKeySecret: "s"))),
                       ["provider": "oss", "endpoint": "https://oss", "bucket": "b", "access_key_id": "id", "access_key_secret": "s"])
    }

    func testCreateJobReturnsPlaylistBatch() async throws {
        MockURLProtocol.enqueue(.json(201, """
        {"batch_id":"b-2","total_videos":3,"video_jobs":["j1","j2","j3"],
         "channel_id":"UCHnyfMqiRRG1u-2MsSQLbXA","playlist_id":"UUHnyfMqiRRG1u-2MsSQLbXA"}
        """))
        let result = try await makeClient().createJob(url: "https://www.youtube.com/@veritasium")

        let batch = try XCTUnwrap(result.batch)
        XCTAssertNil(result.jobID)
        XCTAssertEqual(batch.batchID, "b-2")
        XCTAssertEqual(batch.totalVideos, 3)
        XCTAssertEqual(batch.jobIDs, ["j1", "j2", "j3"])
        XCTAssertEqual(batch.channelID, "UCHnyfMqiRRG1u-2MsSQLbXA")
        XCTAssertEqual(batch.playlistID, "UUHnyfMqiRRG1u-2MsSQLbXA")
    }

    func testCreateJobReturnsSpotifyShowBatch() async throws {
        MockURLProtocol.enqueue(.json(201, """
        {"batch_id":"b-1","total_episodes":2,"paused":true,
         "episodes":[{"job_id":"uuid-1","url":"https://open.spotify.com/episode/abc","title":"Episode 1",
                      "description":"Intro","release_date":"2024-01-15"},
                     {"job_id":"uuid-2","url":"https://open.spotify.com/episode/def","title":"Episode 2"}],
         "episode_jobs":["uuid-1","uuid-2"]}
        """))
        let result = try await makeClient().createJob(CreateJobRequest(
            url: "https://open.spotify.com/show/7iQXmUT7XGuZSzAMjoNWlX", paused: true))

        let batch = try XCTUnwrap(result.batch)
        XCTAssertEqual(batch.totalEpisodes, 2)
        XCTAssertEqual(batch.paused, true)
        XCTAssertEqual(batch.episodes?.first?.contentDescription, "Intro")
        XCTAssertEqual(batch.episodes?.last?.title, "Episode 2")
        XCTAssertEqual(batch.jobIDs, ["uuid-1", "uuid-2"])
        XCTAssertEqual(lastRequest?.jsonBody?["paused"] as? Bool, true)
    }

    func testGetJobDecodesCompletedJob() async throws {
        MockURLProtocol.enqueue(.json(200, """
        {"id":"550e8400-e29b-41d4-a716-446655440000","url":"https://youtube.com/watch?v=dQw4w9WgXcQ",
         "status":"Completed","s3_url":"https://cdn.example.com/videos/video.mp4?X-Amz-Algorithm=x",
         "subtitle_url":null,"error":null,"step":"Finished","title":"Rick Astley",
         "description":"The official video","release_date":"2009-10-25T00:00:00Z","folder":"music-videos",
         "download_speed_mbps":45.2,"upload_speed_mbps":120.5,"extract_duration_ms":800,
         "download_duration_ms":3200,"total_duration_ms":8050,"file_size":52428800,
         "native_video_codec":"avc1","native_audio_codec":"mp4a","download_strategy":"primary",
         "cascade_total_attempts":1,"download_retries":1,"upload_retries":0,"queue_wait_ms":450,
         "requested_quality":"best","actual_quality":"1080p","webhook_status":"delivered",
         "created_at":1705507200000,"finished_at":1705507260000,
         "format":"mp4","video_codec":"copy","max_resolution":"1080","audio_only":false,
         "reencoding_notice":"Re-encoding not applied",
         "clip_files":[{"clip_start":"10","clip_end":"20","s3_key":"videos/a.mp4","s3_url":"https://x/a","file_size":1000}]}
        """))
        let job = try await makeClient().getJob(id: "550e8400-e29b-41d4-a716-446655440000")

        XCTAssertEqual(lastRequest?.method, "GET")
        XCTAssertEqual(lastRequest?.url.path, "/jobs/550e8400-e29b-41d4-a716-446655440000")
        XCTAssertNil(lastRequest?.header("Content-Type"))
        XCTAssertEqual(job.status, .completed)
        XCTAssertTrue(job.status.isFinal)
        XCTAssertEqual(job.downloadURL?.host, "cdn.example.com")
        XCTAssertEqual(job.s3URL, "https://cdn.example.com/videos/video.mp4?X-Amz-Algorithm=x")
        XCTAssertNil(job.subtitleURL)
        XCTAssertEqual(job.contentDescription, "The official video")
        XCTAssertEqual(job.fileSize, 52_428_800)
        XCTAssertEqual(job.actualQuality, "1080p")
        XCTAssertEqual(job.metrics.downloadSpeedMbps, 45.2)
        XCTAssertEqual(job.metrics.totalDurationMs, 8050)
        XCTAssertEqual(job.metrics.downloadStrategy, "primary")
        XCTAssertEqual(job.options.format, .mp4)
        XCTAssertEqual(job.options.videoCodec, .copy)
        XCTAssertEqual(job.options.maxResolution, .p1080)
        XCTAssertEqual(job.options.audioOnly, false)
        XCTAssertEqual(job.reencodingNotice, "Re-encoding not applied")
        XCTAssertEqual(job.clipFiles?.first?.s3Key, "videos/a.mp4")
        XCTAssertEqual(job.createdDate, Date(timeIntervalSince1970: 1_705_507_200))
        XCTAssertEqual(job.finishedDate, Date(timeIntervalSince1970: 1_705_507_260))
    }

    func testGetJobDecodesTypedWarning() async throws {
        MockURLProtocol.enqueue(.json(200, """
        {"id":"j","url":"https://youtube.com/watch?v=x","status":"Warning","error":"geo","error_type":"warning",
         "failure_kind":"geo_blocked","step":"Warning",
         "failure":{"kind":"geo_blocked","message":"geo","allowed_countries":["US","CA"],"detected_by":"precheck"}}
        """))
        let job = try await makeClient().getJob(id: "j")

        XCTAssertEqual(job.status, .warning)
        XCTAssertEqual(job.errorType, .warning)
        XCTAssertEqual(job.failureKind, .geoBlocked)
        XCTAssertEqual(job.failure?.allowedCountries, ["US", "CA"])
        XCTAssertEqual(job.failure?.detectedBy, .precheck)
        XCTAssertNil(job.failure?.blockedCountries)
    }

    func testUnknownStatusAndUnexpectedFieldTypesDoNotBreakDecoding() async throws {
        MockURLProtocol.enqueue(.json(200, """
        {"id":"j","url":"u","status":"Archived","file_size":"not a number","failure_kind":"storage_unreachable",
         "new_field":{"nested":true}}
        """))
        let job = try await makeClient().getJob(id: "j")

        XCTAssertEqual(job.status, .unknown("Archived"))
        XCTAssertFalse(job.status.isFinal)
        XCTAssertNil(job.fileSize)
        XCTAssertEqual(job.failureKind?.rawValue, "storage_unreachable")
    }

    func testListJobsSendsQueryAndDecodesPage() async throws {
        MockURLProtocol.enqueue(.json(200, """
        {"jobs":[{"id":"a","url":"u1","status":"Completed","s3_key":"videos/my-video.mp4","error":null,
                  "error_type":null,"step":"Finished","created_at":1705507200000,"finished_at":1705507260000,
                  "file_size":52428800},
                 {"id":"b","url":"u2","status":"Processing","s3_key":null,"step":"Downloading",
                  "created_at":1705507100000,"finished_at":null,"file_size":null}],
         "total":142,"limit":20,"offset":40}
        """))
        let page = try await makeClient().listJobs(limit: 20, offset: 40, status: .cancelledByAdmin)

        let components = URLComponents(url: try XCTUnwrap(lastRequest?.url), resolvingAgainstBaseURL: false)
        XCTAssertEqual(components?.path, "/jobs")
        XCTAssertEqual(components?.queryItems, [
            URLQueryItem(name: "limit", value: "20"),
            URLQueryItem(name: "offset", value: "40"),
            URLQueryItem(name: "status", value: "cancelled_by_admin"),
        ])
        XCTAssertEqual(page.total, 142)
        XCTAssertEqual(page.offset, 40)
        XCTAssertEqual(page.jobs.map(\.id), ["a", "b"])
        XCTAssertEqual(page.jobs[0].s3Key, "videos/my-video.mp4")
        XCTAssertEqual(page.jobs[1].status, .processing)
        XCTAssertNil(page.jobs[1].finishedAt)
    }

    func testListJobsWithoutParametersSendsNoQuery() async throws {
        MockURLProtocol.enqueue(.json(200, #"{"jobs":[],"total":0,"limit":20,"offset":0}"#))
        _ = try await makeClient().listJobs()
        XCTAssertEqual(lastRequest?.url.absoluteString, "https://api.test.invalid/jobs")
    }

    func testCancelRetryAndDeleteFile() async throws {
        MockURLProtocol.enqueue(
            .json(200, #"{"message":"Cancellation requested","job_id":"j1","status":"cancelling"}"#),
            .json(201, #"{"job_id":"j2","original_job_id":"j1","message":"Job re-queued successfully"}"#),
            .json(200, #"{"message":"Clips deleted successfully","job_id":"j1","deleted_files":2}"#),
            .json(200, #"{"message":"File deleted successfully","job_id":"j1","deleted_key":"videos/my-video.mp4"}"#)
        )
        let client = makeClient()

        let cancel = try await client.cancelJob(id: "j1")
        XCTAssertEqual(cancel.status, .cancelling)
        XCTAssertEqual(MockURLProtocol.requests[0].method, "DELETE")
        XCTAssertEqual(MockURLProtocol.requests[0].url.path, "/jobs/j1")

        let retry = try await client.retryJob(id: "j1")
        XCTAssertEqual(retry.jobID, "j2")
        XCTAssertEqual(retry.originalJobID, "j1")
        XCTAssertEqual(MockURLProtocol.requests[1].method, "POST")
        XCTAssertEqual(MockURLProtocol.requests[1].url.path, "/jobs/j1/retry")

        let clips = try await client.deleteJobFile(id: "j1")
        XCTAssertEqual(clips.deletedFiles, 2)
        XCTAssertNil(clips.deletedKey)
        XCTAssertEqual(MockURLProtocol.requests[2].method, "DELETE")
        XCTAssertEqual(MockURLProtocol.requests[2].url.path, "/jobs/j1/file")
        XCTAssertTrue(MockURLProtocol.requests[2].body?.isEmpty ?? true)

        let single = try await client.deleteJobFile(id: "j1", storage: .s3(S3Storage(
            endpoint: "https://acct.r2.cloudflarestorage.com", bucket: "b", region: "auto",
            accessKey: "ak", secretKey: "sk")))
        XCTAssertEqual(single.deletedKey, "videos/my-video.mp4")
        let storage = try XCTUnwrap(MockURLProtocol.requests[3].jsonBody?["storage"] as? [String: String])
        XCTAssertEqual(storage["provider"], "s3")
        XCTAssertEqual(storage["region"], "auto")
    }

    func testIDsAreEncodedAsOnePathSegment() async throws {
        MockURLProtocol.enqueue(.json(200, #"{"id":"x","url":"u","status":"Pending"}"#))
        _ = try await makeClient().getJob(id: "../usage?limit=1#x")
        XCTAssertEqual(lastRequest?.url.absoluteString, "https://api.test.invalid/jobs/..%2Fusage%3Flimit%3D1%23x")
    }

    func testDotSegmentIDsAreRejectedBeforeSending() async throws {
        for id in [".", ".."] {
            MockURLProtocol.enqueue(.json(200, #"{"job_id":"x"}"#))
            let error = await captureError { try await self.makeClient().deleteJobFile(id: id) }
            guard case .invalidArgument? = error as? TornadoError else { return XCTFail("\(String(describing: error))") }
        }
        XCTAssertEqual(MockURLProtocol.requests.map(\.url.absoluteString), [])
    }

    func testEmptyIDIsRejectedBeforeSending() async throws {
        let error = await captureError { try await self.makeClient().getJob(id: "") }
        guard case .invalidArgument = error as? TornadoError else { return XCTFail("\(String(describing: error))") }
        XCTAssertTrue(MockURLProtocol.requests.isEmpty)
    }

    func testBaseURLWithPathPrefix() async throws {
        MockURLProtocol.enqueue(.json(200, #"{"client_name":"c","usage_count":0,"storage_usage_gb":0}"#))
        _ = try await makeClient(baseURL: URL(string: "https://gateway.test.invalid/tornado/")!).getUsage()
        XCTAssertEqual(lastRequest?.url.absoluteString, "https://gateway.test.invalid/tornado/usage")
    }

    func testWaitForJobPollsUntilFinalStatus() async throws {
        MockURLProtocol.enqueue(
            .json(200, #"{"id":"j","url":"u","status":"Pending","step":"Queued"}"#),
            .json(200, #"{"id":"j","url":"u","status":"Processing","step":"Downloading"}"#),
            .json(200, #"{"id":"j","url":"u","status":"Completed","s3_url":"https://x/y.mp4","step":"Finished"}"#)
        )
        let job = try await makeClient().waitForJob(id: "j", pollInterval: 2, timeout: 60)

        XCTAssertEqual(job.status, .completed)
        XCTAssertEqual(MockURLProtocol.requests.count, 3)
        XCTAssertEqual(clock.sleeps, [2, 2])
    }

    func testWaitForJobReturnsNonSuccessFinalStatus() async throws {
        MockURLProtocol.enqueue(.json(200, #"{"id":"j","url":"u","status":"Skipped","error_type":"warning"}"#))
        let job = try await makeClient().waitForJob(id: "j")
        XCTAssertEqual(job.status, .skipped)
        XCTAssertTrue(clock.sleeps.isEmpty)
    }

    func testWaitForJobThrowsAtDeadlineWithLastState() async throws {
        for _ in 0..<10 {
            MockURLProtocol.enqueue(.json(200, #"{"id":"j","url":"u","status":"Processing","step":"Muxing"}"#))
        }
        let error = await captureError { try await self.makeClient().waitForJob(id: "j", pollInterval: 4, timeout: 10) }

        guard case .jobWaitTimedOut(let last, let timeout)? = error as? TornadoError else {
            return XCTFail("Unexpected error \(String(describing: error))")
        }
        XCTAssertEqual(last.status, .processing)
        XCTAssertEqual(last.step, "Muxing")
        XCTAssertEqual(timeout, 10)
        // Polls at t=0, 4, 8, 10: the last sleep is shortened to the deadline.
        XCTAssertEqual(clock.sleeps, [4, 4, 2])
        XCTAssertEqual(MockURLProtocol.requests.count, 4)
    }

    func testJobStatusValues() {
        let documented = ["Pending", "Processing", "Completed", "Failed", "Warning", "Skipped", "Cancelled", "CancelledByAdmin"]
        for raw in documented {
            let status = JobStatus(rawValue: raw)
            XCTAssertNotEqual(status, .unknown(raw), raw)
            XCTAssertEqual(status.rawValue, raw)
        }
        XCTAssertEqual(documented.map { JobStatus(rawValue: $0).isFinal },
                       [false, false, true, true, true, true, true, true])
    }
}
