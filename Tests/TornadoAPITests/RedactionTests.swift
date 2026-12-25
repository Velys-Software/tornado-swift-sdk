import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import TornadoAPI

/// The API key and storage credentials must never show up in printed values.
final class RedactionTests: MockedTestCase {
    private func renderings(of value: Any) -> [String] {
        var dumped = ""
        dump(value, to: &dumped)
        return [String(describing: value), String(reflecting: value), "\(value)", dumped]
    }

    func testClientNeverPrintsTheKey() {
        let client = makeClient()
        for text in renderings(of: client) {
            XCTAssertFalse(text.contains(testAPIKey), text)
        }
        XCTAssertTrue(String(describing: client).contains("api.test.invalid"))
    }

    func testAPIKeyWrapperIsOpaque() {
        for text in renderings(of: APIKey(testAPIKey)) {
            XCTAssertFalse(text.contains(testAPIKey), text)
        }
    }

    func testErrorsNeverContainTheKeyEvenIfTheServerEchoesIt() async throws {
        MockURLProtocol.enqueue(.json(401, """
        {"error":"invalid_api_key","message":"Key \(testAPIKey) is not valid","echo":{"key":"\(testAPIKey)"}}
        """))
        let error = await captureError { try await self.makeClient().getUsage() }
        let apiError = try XCTUnwrap((error as? TornadoError)?.apiError)

        XCTAssertEqual(apiError.code, "invalid_api_key")
        XCTAssertEqual(apiError.message, "Key <redacted> is not valid")
        var texts = renderings(of: try XCTUnwrap(error))
        texts.append((error as? LocalizedError)?.errorDescription ?? "")
        texts.append(apiError.rawBody ?? "")
        texts.append(String(describing: apiError.body))
        for text in texts {
            XCTAssertFalse(text.contains(testAPIKey), text)
        }
    }

    func testRawBodyLimitDoesNotCutTheKeyBeforeItIsRemoved() async throws {
        MockURLProtocol.enqueue(.text(401, String(repeating: "x", count: 4080) + testAPIKey))
        let error = await captureError { try await self.makeClient().getUsage() }
        let rawBody = try XCTUnwrap((error as? TornadoError)?.apiError?.rawBody)
        XCTAssertFalse(rawBody.contains(testAPIKey.prefix(10)), String(rawBody.suffix(30)))
        XCTAssertLessThanOrEqual(rawBody.utf8.count, 4096)
    }

    func testRedirectGuardKeepsOnlyTheSameOrigin() throws {
        let origin = URL(string: "https://api.test.invalid/usage")!
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let response = try XCTUnwrap(HTTPURLResponse(url: origin, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: nil))
        func followed(_ target: String, method: String = "GET") -> URL? {
            var original = URLRequest(url: origin)
            original.httpMethod = method
            var result: URL?
            SameOriginRedirectGuard().urlSession(
                session, task: session.dataTask(with: original), willPerformHTTPRedirection: response,
                newRequest: URLRequest(url: URL(string: target)!), completionHandler: { result = $0?.url }
            )
            return result
        }

        XCTAssertEqual(followed("https://api.test.invalid/v2/usage")?.path, "/v2/usage")
        XCTAssertNil(followed("https://elsewhere.test.invalid/usage"))
        XCTAssertNil(followed("http://api.test.invalid/usage"))
        XCTAssertNil(followed("https://api.test.invalid:8443/usage"))
        // A write must not come back as a read whose answer says nothing about it.
        XCTAssertNil(followed("https://api.test.invalid/v2/jobs", method: "POST"))
    }

    // Foundation on Linux stops the process when a URLProtocol reports a redirect.
    #if !canImport(FoundationNetworking)
    func testKeyIsNotForwardedOnCrossOriginRedirect() async throws {
        MockURLProtocol.enqueue(
            .redirect(to: URL(string: "https://elsewhere.test.invalid/collect")!),
            .json(200, #"{"client_name":"c","usage_count":0,"storage_usage_gb":0}"#)
        )
        let error = await captureError { try await self.makeClient().getUsage() }

        XCTAssertEqual((error as? TornadoError)?.apiError?.statusCode, 302)
        XCTAssertFalse(MockURLProtocol.requests.contains { $0.url.host == "elsewhere.test.invalid" })
    }

    func testSameOriginRedirectIsFollowed() async throws {
        MockURLProtocol.enqueue(
            .redirect(to: URL(string: "https://api.test.invalid/usage/")!),
            .json(200, #"{"client_name":"c","usage_count":7,"storage_usage_gb":0}"#)
        )
        let usage = try await makeClient().getUsage()

        XCTAssertEqual(usage.usageCount, 7)
        XCTAssertEqual(MockURLProtocol.requests.last?.header("x-api-key"), testAPIKey)
    }
    #endif

    func testRequestsDoNotPrintStorageCredentialsOrCookies() {
        let request = CreateJobRequest(
            url: "https://www.youtube.com/watch?v=VIDEO_ID",
            storage: .s3(S3Storage(endpoint: "https://s3.example.com", bucket: "bucket-name", region: "us-east-1",
                                   accessKey: "AKIA_ACCESS_VALUE", secretKey: "SECRET_VALUE_123")),
            cookies: "COOKIE_FILE_CONTENT"
        )
        let others: [Any] = [
            InlineStorage.blob(AzureBlobStorage(accountName: "acct", container: "c", accountKey: "AZURE_KEY_VALUE")),
            InlineStorage.gcs(GCSStorage(projectID: "p", bucket: "b", serviceAccountJSON: "GCS_JSON_VALUE")),
            InlineStorage.oss(OSSStorage(endpoint: "e", bucket: "b", accessKeyID: "OSS_ID_VALUE", accessKeySecret: "OSS_SECRET_VALUE")),
        ]
        let secrets = ["AKIA_ACCESS_VALUE", "SECRET_VALUE_123", "COOKIE_FILE_CONTENT", "AZURE_KEY_VALUE",
                       "GCS_JSON_VALUE", "OSS_ID_VALUE", "OSS_SECRET_VALUE"]

        let texts = renderings(of: request) + others.flatMap(renderings(of:))
        for text in texts {
            for secret in secrets {
                XCTAssertFalse(text.contains(secret), "\(secret) in \(text)")
            }
        }
        XCTAssertTrue(String(describing: request).contains("bucket-name"))
    }
}
