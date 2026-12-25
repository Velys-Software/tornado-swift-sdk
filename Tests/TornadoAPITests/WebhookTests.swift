import Foundation
import XCTest
@testable import TornadoAPI

final class WebhookTests: XCTestCase {
    // MARK: Simple key (organization endpoints)

    func testSimpleKey() {
        XCTAssertTrue(TornadoWebhook.isValidKey("whk_saved_key", expected: "whk_saved_key"))
        XCTAssertFalse(TornadoWebhook.isValidKey("whk_saved_kez", expected: "whk_saved_key"))
        XCTAssertFalse(TornadoWebhook.isValidKey("whk_saved_key_longer", expected: "whk_saved_key"))
        XCTAssertFalse(TornadoWebhook.isValidKey(nil, expected: "whk_saved_key"))
        XCTAssertFalse(TornadoWebhook.isValidKey("", expected: ""))
        XCTAssertFalse(TornadoWebhook.isValidKey("anything", expected: ""))
        XCTAssertEqual(TornadoWebhook.keyHeaderName, "X-Tornado-Webhook-Key")
    }

    func testSimpleKeyIsFoundWhateverTheCaseOfTheHeaderName() {
        for name in ["X-Tornado-Webhook-Key", "x-tornado-webhook-key"] {
            XCTAssertTrue(TornadoWebhook.isValidKey(in: ["Host": "h", name: "whk"], expected: "whk"), name)
            XCTAssertFalse(TornadoWebhook.isValidKey(in: [name: "other"], expected: "whk"), name)
        }
        XCTAssertFalse(TornadoWebhook.isValidKey(in: ["Host": "whk"], expected: "whk"))
        // Two values for one header: neither can be trusted.
        XCTAssertFalse(TornadoWebhook.isValidKey(
            in: ["X-Tornado-Webhook-Key": "whk", "x-tornado-webhook-key": "other"], expected: "whk"))
    }

    // MARK: Signature header

    func testParseSignatureHeader() throws {
        let parsed = try TornadoWebhook.parseSignatureHeader("t=1700000000,v1=abcdef01")
        XCTAssertEqual(parsed.timestamp, 1_700_000_000)
        XCTAssertEqual(parsed.rawTimestamp, "1700000000")
        XCTAssertEqual(parsed.signatures, ["abcdef01"])

        let several = try TornadoWebhook.parseSignatureHeader(" t=1 , v1=aa, v1=bb ,v0=cc")
        XCTAssertEqual(several.signatures, ["aa", "bb"])

        for malformed in ["", "v1=aa", "t=1", "t=abc,v1=aa", "garbage"] {
            XCTAssertThrowsError(try TornadoWebhook.parseSignatureHeader(malformed), malformed) { error in
                XCTAssertEqual(error as? WebhookVerificationError, .malformedHeader)
            }
        }
        XCTAssertEqual(TornadoWebhook.signatureHeaderName, "X-Tornado-Signature")
    }

    func testHexDecodingAndConstantTimeComparison() {
        XCTAssertEqual(TornadoWebhook.hexBytes("00ff10Ab"), [0x00, 0xFF, 0x10, 0xAB])
        XCTAssertNil(TornadoWebhook.hexBytes("abc"))
        XCTAssertNil(TornadoWebhook.hexBytes("zz"))
        XCTAssertNil(TornadoWebhook.hexBytes(""))
        XCTAssertTrue(TornadoWebhook.constantTimeEquals([1, 2, 3], [1, 2, 3]))
        XCTAssertFalse(TornadoWebhook.constantTimeEquals([1, 2, 3], [1, 2, 4]))
        XCTAssertFalse(TornadoWebhook.constantTimeEquals([1, 2], [1, 2, 3]))
    }

    // MARK: Signature verification mechanism
    //
    // The documentation does not publish the digest or the signed layout, so these tests
    // use a layout and an HMAC function chosen for the test: they check the mechanism
    // (raw bytes, constant-time comparison, replay window), not Tornado's contract.

    private let secret = Data("test-signing-secret".utf8)
    private let body = Data(#"{"type":"job_completed","job_id":"j1","status":"completed","url":"u"}"#.utf8)
    private let now = Date(timeIntervalSince1970: 1_700_000_000)
    private let layout: (String, Data) -> Data = { timestamp, payload in Data("\(timestamp).".utf8) + payload }

    /// Deterministic stand-in for an HMAC, available on every platform.
    private let testHMAC = WebhookHMAC { key, message in
        var state: UInt64 = 0xcbf2_9ce4_8422_2325
        var output = Data()
        for byte in key + message {
            state = (state ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
            output.append(UInt8(truncatingIfNeeded: state >> 56))
        }
        return output.suffix(32)
    }

    private func header(timestamp: Int64, hmac: WebhookHMAC, payload: Data? = nil) -> String {
        let mac = hmac.compute(secret, layout(String(timestamp), payload ?? body))
        return "t=\(timestamp),v1=" + mac.map { String(format: "%02x", $0) }.joined()
    }

    private func verify(_ header: String?, payload: Data? = nil, tolerance: TimeInterval = 300) throws {
        try TornadoWebhook.verifySignature(payload: payload ?? body, header: header, secret: secret,
                                           tolerance: tolerance, hmac: testHMAC, signedContent: layout, now: now)
    }

    func testValidSignatureIsAccepted() throws {
        let valid = header(timestamp: 1_700_000_000 - 30, hmac: testHMAC)
        XCTAssertNoThrow(try verify(valid))
        XCTAssertNoThrow(try verify(valid.uppercased().replacingOccurrences(of: "T=", with: "t=").replacingOccurrences(of: "V1=", with: "v1=")))
        // Any of several v1 values can match (secret rotation).
        let rotated = "t=\(1_700_000_000 - 30),v1=00ff,v1=" + valid.components(separatedBy: "v1=")[1]
        XCTAssertNoThrow(try verify(rotated))
    }

    func testSignatureIsFoundWhateverTheCaseOfTheHeaderName() throws {
        func verify(_ headers: [String: String]) throws {
            try TornadoWebhook.verifySignature(payload: body, headers: headers, secret: secret, tolerance: 300,
                                               hmac: testHMAC, signedContent: layout, now: now)
        }
        let valid = header(timestamp: 1_700_000_000, hmac: testHMAC)
        for name in ["X-Tornado-Signature", "x-tornado-signature"] {
            XCTAssertNoThrow(try verify([name: valid]), name)
        }
        XCTAssertThrowsError(try verify(["Host": valid])) {
            XCTAssertEqual($0 as? WebhookVerificationError, .missingSignature)
        }
    }

    func testEmptySecretIsRejected() {
        let mac = testHMAC.compute(Data(), layout("1700000000", body))
        let forged = "t=1700000000,v1=" + mac.map { String(format: "%02x", $0) }.joined()
        XCTAssertThrowsError(try TornadoWebhook.verifySignature(
            payload: body, header: forged, secret: Data(), tolerance: 300,
            hmac: testHMAC, signedContent: layout, now: now)) { error in
            XCTAssertEqual(error as? WebhookVerificationError, .signatureMismatch)
        }
    }

    func testTamperedBodyIsRejected() {
        let valid = header(timestamp: 1_700_000_000, hmac: testHMAC)
        var tampered = body
        tampered.append(0x20)
        XCTAssertThrowsError(try verify(valid, payload: tampered)) { error in
            XCTAssertEqual(error as? WebhookVerificationError, .signatureMismatch)
        }
    }

    func testReplayWindowIsEnforcedInBothDirections() {
        for offset in [-301, 301] as [Int64] {
            let signed = header(timestamp: 1_700_000_000 + offset, hmac: testHMAC)
            XCTAssertThrowsError(try verify(signed)) { error in
                XCTAssertEqual(error as? WebhookVerificationError, .timestampOutsideTolerance)
            }
        }
        XCTAssertNoThrow(try verify(header(timestamp: 1_700_000_000 + 299, hmac: testHMAC)))
    }

    func testMissingOrMalformedSignatureIsRejected() {
        XCTAssertThrowsError(try verify(nil)) { XCTAssertEqual($0 as? WebhookVerificationError, .missingSignature) }
        XCTAssertThrowsError(try verify("")) { XCTAssertEqual($0 as? WebhookVerificationError, .missingSignature) }
        XCTAssertThrowsError(try verify("t=1700000000,v1=not-hex")) {
            XCTAssertEqual($0 as? WebhookVerificationError, .signatureMismatch)
        }
        XCTAssertThrowsError(try verify("v1=abcd")) { XCTAssertEqual($0 as? WebhookVerificationError, .malformedHeader) }
    }

    #if canImport(CryptoKit)
    func testCryptoKitHMACMatchesRFC4231() {
        // RFC 4231, test case 2.
        let key = Data("Jefe".utf8)
        let message = Data("what do ya want for nothing?".utf8)
        func hex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
        XCTAssertEqual(hex(WebhookHMAC.sha256.compute(key, message)),
                       "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843")
        XCTAssertEqual(hex(WebhookHMAC.sha512.compute(key, message)),
                       "164b7a7bfcf819e2e395fbe73b56e0a387bd64222e831fd610270cd7ea250554"
                       + "9758bf75c05a994a6d034f65f8f0e6fdcaeab1a34d4a6b4b636e070a38bce737")
    }

    func testVerificationWithCryptoKitSHA256() throws {
        let signed = header(timestamp: 1_700_000_000, hmac: .sha256)
        XCTAssertNoThrow(try TornadoWebhook.verifySignature(payload: body, header: signed, secret: secret,
                                                            tolerance: 60, hmac: .sha256, signedContent: layout, now: now))
        XCTAssertThrowsError(try TornadoWebhook.verifySignature(payload: body, header: signed, secret: Data("other".utf8),
                                                                tolerance: 60, hmac: .sha256, signedContent: layout, now: now))
    }
    #endif

    // MARK: Event decoding

    func testDecodeCompletedEvent() throws {
        let event = try TornadoWebhook.decodeEvent(Data("""
        {"type":"job_completed","job_id":"550e8400","status":"completed","url":"https://youtube.com/watch?v=x",
         "key":"videos/my-video.mp4","s3_url":null,"folder":"my-folder","title":"My Video Title",
         "description":"Video description","release_date":"2026-01-19T06:00:00Z","channel":"My Channel","reencoding_notice":"n",
         "content_notice":{"code":"beginning_unavailable","message":"m","estimated_start_seconds":1764.0,"first_served_segment":1764},
         "subtitle_key":"videos/my-video.en.vtt","subtitle_url":"https://bucket/sub.vtt",
         "clip_files":[{"clip_start":"0","clip_end":"10","s3_key":"k","s3_url":"https://u","file_size":5}]}
        """.utf8))
        guard case .jobCompleted(let completed) = event else { return XCTFail("\(event)") }
        XCTAssertEqual(completed.jobID, "550e8400")
        XCTAssertEqual(completed.key, "videos/my-video.mp4")
        XCTAssertNil(completed.s3URL)
        XCTAssertEqual(completed.contentDescription, "Video description")
        XCTAssertEqual(completed.subtitleKey, "videos/my-video.en.vtt")
        XCTAssertEqual(completed.clipFiles?.count, 1)
        XCTAssertEqual(completed.channel, "My Channel")
        XCTAssertEqual(completed.reencodingNotice, "n")
        XCTAssertEqual(completed.contentNotice?.code, "beginning_unavailable")
        XCTAssertEqual(completed.contentNotice?.firstServedSegment, 1764)
    }

    func testDecodeFailureWarningSkippedProcessingProgressAndBatchEvents() throws {
        func decode(_ json: String) throws -> WebhookEvent { try TornadoWebhook.decodeEvent(Data(json.utf8)) }

        guard case .jobFailed(let failed) = try decode(#"{"type":"job_failed","job_id":"j","status":"failed","url":"u","error":"Video unavailable","failure_kind":null,"failure":null}"#)
        else { return XCTFail() }
        XCTAssertEqual(failed.error, "Video unavailable")
        XCTAssertNil(failed.failureKind)

        guard case .jobWarning(let warning) = try decode(#"{"type":"job_warning","job_id":"j","status":"warning","url":"u","error":"live","failure_kind":"live_upcoming","failure":{"kind":"live_upcoming","scheduled_start_unix":1789000000,"detected_by":"native"}}"#)
        else { return XCTFail() }
        XCTAssertEqual(warning.failureKind, .liveUpcoming)
        XCTAssertEqual(warning.failure?.scheduledStart, Date(timeIntervalSince1970: 1_789_000_000))

        guard case .jobSkipped(let skipped) = try decode(#"{"type":"job_skipped","job_id":"j","status":"skipped","url":"u","reason":"DRM"}"#)
        else { return XCTFail() }
        XCTAssertEqual(skipped.reason, "DRM")

        guard case .jobProcessing(let processing) = try decode(#"{"type":"job_processing","job_id":"j","status":"processing","url":"u","message":"Job Started by Worker"}"#)
        else { return XCTFail() }
        XCTAssertEqual(processing.message, "Job Started by Worker")

        guard case .progress(let progress) = try decode(#"{"type":"progress","job_id":"j","url":"u","stage":"mux_complete","progress_percent":66}"#)
        else { return XCTFail() }
        XCTAssertEqual(progress.stage, .muxComplete)
        XCTAssertEqual(progress.progressPercent, 66)

        guard case .batchCompleted(let batch) = try decode(#"{"type":"batch_completed","batch_id":"b","status":"finished","show_url":"https://open.spotify.com/show/x","folder":null,"total_episodes":142,"completed_episodes":140,"failed_episodes":2,"skipped_episodes":0}"#)
        else { return XCTFail() }
        XCTAssertEqual(batch.status, .finished)
        XCTAssertEqual(batch.failedEpisodes, 2)

        guard case .unknown(let type, let payload) = try decode(#"{"type":"job_archived","job_id":"j"}"#)
        else { return XCTFail() }
        XCTAssertEqual(type, "job_archived")
        XCTAssertEqual(payload["job_id"]?.stringValue, "j")
    }

    func testDecodeOrganizationEvent() throws {
        let event = try TornadoWebhook.decodeOrganizationEvent(Data("""
        {"event":"job.completed","delivery_id":"d-1","at":"2026-12-01T10:00:00Z","data":{"job_id":"j-1"}}
        """.utf8))
        XCTAssertEqual(event.event, .jobCompleted)
        XCTAssertEqual(event.deliveryID, "d-1")
        XCTAssertEqual(event.jobID, "j-1")
    }
}
