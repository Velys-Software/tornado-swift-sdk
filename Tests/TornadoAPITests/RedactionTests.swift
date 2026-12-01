import Foundation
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
