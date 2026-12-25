import Foundation
import XCTest
@testable import TornadoAPI

/// Every response field of the API documentation, listed in `documented_fields.json`, is read.
final class DocumentedFieldsTests: MockedTestCase {
    private static let job = """
    {"id":"j","url":"u","status":"Completed","s3_url":"s","s3_key":"k","subtitle_url":"s","thumbnail_url":"t","error":"e",
     "content_notice":{"code":"beginning_unavailable","message":"m","estimated_start_seconds":33037.998,
                       "first_served_segment":16519,"delivered_seconds":9862.002,"source_duration_seconds":42900},
     "error_type":"error","step":"s","title":"t","description":"d","release_date":"r","folder":"f",
     "requested_quality":"best","actual_quality":"1080p","batch_id":"b","download_speed_mbps":1,"upload_speed_mbps":1,
     "extract_duration_ms":1,"download_duration_ms":1,"mux_duration_ms":1,"upload_duration_ms":1,"total_duration_ms":1,
     "precheck_duration_ms":1,"io_wait_ms":1,"cpu_wait_ms":1,"upload_wait_ms":1,"subtitle_duration_ms":1,"file_move_ms":1,
     "file_size":1,"native_video_codec":"avc1","native_audio_codec":"mp4a","download_strategy":"primary",
     "cascade_total_attempts":1,"download_retries":1,"upload_retries":1,"queue_wait_ms":1,"webhook_status":"delivered",
     "created_at":1,"finished_at":1,"reencoding_notice":"n"}
    """

    /// Fields whose removal changes the decoded value or prevents decoding.
    private func fieldsRead<T: Decodable & Equatable>(_ type: T.Type, in sample: String) throws -> Set<String> {
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(sample.utf8)) as? [String: Any])
        let complete = try JSONDecoder().decode(type, from: Data(sample.utf8))
        return Set(try object.keys.filter { key in
            let partial = try JSONSerialization.data(withJSONObject: object.filter { $0.key != key })
            return (try? JSONDecoder().decode(type, from: partial)) != complete
        })
    }

    func testDocumentedFieldsAreRead() throws {
        let file = try XCTUnwrap(Bundle.module.url(forResource: "documented_fields", withExtension: "json"))
        var documented = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        documented["source"] = nil

        let read: [String: Set<String>] = [
            "job": try fieldsRead(Job.self, in: Self.job),
            "job_list": try fieldsRead(Job.self, in: Self.job)
                .union(fieldsRead(JobPage.self, in: #"{"jobs":[\#(Self.job)],"total":1,"limit":20,"offset":0}"#)),
            "create": try fieldsRead(JobCreation.self, in: #"{"job_id":"j","reencoding_notice":"n"}"#)
                .union(fieldsRead(BatchCreation.self, in: """
                {"batch_id":"b","total_episodes":1,"paused":true,"episodes":[{"job_id":"j"}],"episode_jobs":["j"],
                 "total_videos":1,"video_jobs":["j"],"reencoding_notice":"n"}
                """)),
            "bulk": try fieldsRead(BulkJobResult.self, in: """
            {"batch_id":"b","total_jobs":1,"job_ids":["j"],"rejected_jobs":[1],"reencoding_notice":"n"}
            """),
            "retry": try fieldsRead(RetryJobResult.self, in: """
            {"job_id":"k","original_job_id":"j","message":"m","reencoding_notice":"n"}
            """),
            "batch": try fieldsRead(Batch.self, in: """
            {"id":"b","show_url":"u","status":"finished","folder":"f","total_episodes":3,"completed_episodes":1,
             "failed_episodes":1,"skipped_episodes":1,"episode_jobs":["j"]}
            """),
            "cancel": try fieldsRead(CancelJobResult.self, in: #"{"message":"m","job_id":"j","status":"cancelled"}"#),
        ]
        XCTAssertEqual(Set(read.keys), Set(documented.keys))
        for (response, fields) in documented {
            let fields = try XCTUnwrap(fields as? [String])
            XCTAssertEqual(Set(fields).subtracting(read[response] ?? []), [], response)
        }
    }

    func testContentNoticeFields() throws {
        let notice = try XCTUnwrap(JSONDecoder().decode(Job.self, from: Data(Self.job.utf8)).contentNotice)
        XCTAssertEqual(notice.code, "beginning_unavailable")
        XCTAssertEqual(notice.message, "m")
        XCTAssertEqual(notice.estimatedStartSeconds, 33037.998)
        XCTAssertEqual(notice.firstServedSegment, 16519)
        XCTAssertEqual(notice.deliveredSeconds, 9862.002)
        XCTAssertEqual(notice.sourceDurationSeconds, 42900)
    }

    func testCreationNoticeIsReturnedWithTheResult() async throws {
        MockURLProtocol.enqueue(
            .json(201, #"{"job_id":"j","reencoding_notice":"Original file delivered."}"#),
            .json(201, #"{"batch_id":"b","total_videos":1,"video_jobs":["j"],"reencoding_notice":"Original file delivered."}"#)
        )
        let job = try await makeClient().createJobWithNotice(CreateJobRequest(url: "u"))
        XCTAssertEqual(job.result, .job(id: "j"))
        XCTAssertEqual(job.reencodingNotice, "Original file delivered.")

        let batch = try await makeClient().createJobWithNotice(CreateJobRequest(url: "u"))
        XCTAssertEqual(batch.reencodingNotice, "Original file delivered.")
        XCTAssertEqual(batch.result.batch?.reencodingNotice, "Original file delivered.")
    }
}
