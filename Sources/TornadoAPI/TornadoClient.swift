import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Client for the Tornado API.
///
/// ```swift
/// let tornado = TornadoClient(apiKey: "sk_…")
/// let result = try await tornado.createJob(CreateJobRequest(url: "https://www.youtube.com/watch?v=…"))
/// ```
///
/// The client is safe to share between tasks. Every request sends the key in the
/// `x-api-key` header and identifies itself with ``userAgent``. The key never
/// appears in descriptions, dumps or errors produced by this SDK.
public final class TornadoClient: @unchecked Sendable {
    // @unchecked: every stored property is immutable, and URLSession is thread-safe.

    /// Version of this SDK.
    public static let version = "0.1.0"
    /// `User-Agent` sent with every request. The API's edge protection refuses requests
    /// without a recognizable user agent.
    public static let userAgent = "tornado-sdk-swift/\(version)"

    /// Settings of this client.
    public let configuration: TornadoConfiguration

    private let apiKey: APIKey
    private let session: URLSession
    private let environment: ClientEnvironment

    /// Creates a client.
    ///
    /// - Parameters:
    ///   - apiKey: Your API key.
    ///   - configuration: Base URL, timeouts and retry policy.
    ///   - sessionConfiguration: URLSession settings (proxies, protocol classes…).
    ///     Default: an ephemeral configuration.
    public convenience init(
        apiKey: String,
        configuration: TornadoConfiguration = TornadoConfiguration(),
        sessionConfiguration: URLSessionConfiguration? = nil
    ) {
        self.init(apiKey: apiKey, configuration: configuration,
                  sessionConfiguration: sessionConfiguration, environment: .live)
    }

    init(
        apiKey: String,
        configuration: TornadoConfiguration,
        sessionConfiguration: URLSessionConfiguration?,
        environment: ClientEnvironment
    ) {
        self.apiKey = APIKey(apiKey)
        self.configuration = configuration
        self.environment = environment
        self.session = URLSession(
            configuration: sessionConfiguration ?? .ephemeral,
            delegate: SameOriginRedirectGuard(),
            delegateQueue: nil
        )
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    // MARK: - Jobs

    /// Creates a job (`POST /jobs`).
    ///
    /// A playlist, channel or Spotify show URL creates a batch: the result is then
    /// ``CreateJobResult/batch(_:)``. This request is not retried after an ambiguous
    /// failure unless ``RetryPolicy/retryJobCreationOnAmbiguousFailure`` is set.
    public func createJob(_ request: CreateJobRequest) async throws -> CreateJobResult {
        try await send(Endpoint(method: "POST", path: "/jobs", body: encode(request), isIdempotent: false))
    }

    /// Creates a job for `url` with the default options (`POST /jobs`).
    public func createJob(url: String) async throws -> CreateJobResult {
        try await createJob(CreateJobRequest(url: url))
    }

    /// Reads a job (`GET /jobs/{id}`).
    public func getJob(id: String) async throws -> Job {
        let segment = try pathSegment(id, name: "id")
        return try await send(Endpoint(method: "GET", path: "/jobs/\(segment)", isIdempotent: true))
    }

    /// Lists jobs, newest first (`GET /jobs`).
    ///
    /// - Parameters:
    ///   - limit: Jobs per page. The server default is 20; values above 100 are capped at 100.
    ///   - offset: Jobs to skip.
    ///   - status: Only jobs with this status.
    public func listJobs(limit: Int? = nil, offset: Int? = nil, status: JobStatus? = nil) async throws -> JobPage {
        var query: [URLQueryItem] = []
        if let limit { query.append(URLQueryItem(name: "limit", value: String(limit))) }
        if let offset { query.append(URLQueryItem(name: "offset", value: String(offset))) }
        if let status { query.append(URLQueryItem(name: "status", value: status.listFilterValue)) }
        return try await send(Endpoint(method: "GET", path: "/jobs", queryItems: query, isIdempotent: true))
    }

    /// Cancels a queued or in-flight job (`DELETE /jobs/{id}`).
    ///
    /// An in-flight job answers `cancelling`: poll it to read its final status.
    public func cancelJob(id: String) async throws -> CancelJobResult {
        let segment = try pathSegment(id, name: "id")
        return try await send(Endpoint(method: "DELETE", path: "/jobs/\(segment)", isIdempotent: true))
    }

    /// Creates a new job from a `Failed`, `Warning` or client-`Cancelled` job
    /// (`POST /jobs/{id}/retry`). Cookies sent with the original job are not reused.
    public func retryJob(id: String) async throws -> RetryJobResult {
        let segment = try pathSegment(id, name: "id")
        return try await send(Endpoint(method: "POST", path: "/jobs/\(segment)/retry", isIdempotent: false))
    }

    /// Deletes a job's delivered file, or all files of a multi-clip job (`DELETE /jobs/{id}/file`).
    ///
    /// - Parameter storage: For jobs created with inline S3-compatible storage, the same
    ///   `storage` block as at creation, with credentials allowed to delete.
    ///   `nil` for jobs delivered to a saved destination.
    public func deleteJobFile(id: String, storage: InlineStorage? = nil) async throws -> DeleteJobFileResult {
        let segment = try pathSegment(id, name: "id")
        let body = try storage.map { try encode(DeleteFileBody(storage: $0)) }
        return try await send(Endpoint(method: "DELETE", path: "/jobs/\(segment)/file", body: body, isIdempotent: true))
    }

    /// Polls a job until its status is final, then returns it.
    ///
    /// The returned job can be `Completed` or any other final status: check
    /// ``Job/status`` before using ``Job/s3URL``.
    ///
    /// - Parameters:
    ///   - pollInterval: Seconds between two reads. Default: 3.
    ///   - timeout: Longest total wait, in seconds. Default: 600.
    /// - Throws: ``TornadoError/jobWaitTimedOut(lastKnown:timeout:)`` when the deadline passes.
    public func waitForJob(id: String, pollInterval: TimeInterval = 3, timeout: TimeInterval = 600) async throws -> Job {
        let deadline = environment.now() + max(0, timeout)
        while true {
            let job = try await getJob(id: id)
            if job.status.isFinal { return job }
            let remaining = deadline - environment.now()
            guard remaining > 0 else { throw TornadoError.jobWaitTimedOut(lastKnown: job, timeout: timeout) }
            try await environment.sleep(min(max(0, pollInterval), remaining))
        }
    }

    // MARK: - Bulk

    /// Creates up to 100 jobs sharing the same options (`POST /jobs/bulk`).
    ///
    /// This request is not retried after an ambiguous failure unless
    /// ``RetryPolicy/retryJobCreationOnAmbiguousFailure`` is set.
    public func createBulkJobs(_ request: BulkJobRequest) async throws -> BulkJobResult {
        try await send(Endpoint(method: "POST", path: "/jobs/bulk", body: encode(request), isIdempotent: false))
    }

    // MARK: - Batches

    /// Reads a playlist, channel or Spotify show batch (`GET /batch/{id}`).
    ///
    /// The `batch_id` of a bulk request is not a batch resource.
    public func getBatch(id: String) async throws -> Batch {
        let segment = try pathSegment(id, name: "id")
        return try await send(Endpoint(method: "GET", path: "/batch/\(segment)", isIdempotent: true))
    }

    /// Renames jobs of a paused batch (`PATCH /batch/{id}/jobs`).
    public func renameBatchJobs(id: String, renames: [BatchRename]) async throws -> BatchRenameResult {
        let segment = try pathSegment(id, name: "id")
        let body = try encode(RenameBody(renames: renames))
        return try await send(Endpoint(method: "PATCH", path: "/batch/\(segment)/jobs", body: body, isIdempotent: true))
    }

    /// Starts a paused batch (`POST /batch/{id}/start`). Repeating the call is
    /// documented as safe: children already started are not republished.
    public func startBatch(id: String) async throws -> BatchStartResult {
        let segment = try pathSegment(id, name: "id")
        return try await send(Endpoint(method: "POST", path: "/batch/\(segment)/start", isIdempotent: true))
    }

    /// Polls a batch until it is finished, then returns it.
    ///
    /// - Parameters:
    ///   - pollInterval: Seconds between two reads. Default: 10.
    ///   - timeout: Longest total wait, in seconds. Default: 3600.
    /// - Throws: ``TornadoError/batchWaitTimedOut(lastKnown:timeout:)`` when the deadline passes.
    public func waitForBatch(id: String, pollInterval: TimeInterval = 10, timeout: TimeInterval = 3600) async throws -> Batch {
        let deadline = environment.now() + max(0, timeout)
        while true {
            let batch = try await getBatch(id: id)
            if batch.isFinished { return batch }
            let remaining = deadline - environment.now()
            guard remaining > 0 else { throw TornadoError.batchWaitTimedOut(lastKnown: batch, timeout: timeout) }
            try await environment.sleep(min(max(0, pollInterval), remaining))
        }
    }

    // MARK: - Metadata

    /// Extracts metadata without downloading (`POST /metadata`).
    public func getMetadata(url: String) async throws -> VideoMetadata {
        try await send(Endpoint(method: "POST", path: "/metadata", body: encode(URLBody(url: url)), isIdempotent: true))
    }

    /// Classifies a YouTube URL as a Short, a regular video or a live stream (`POST /is-short`).
    public func isShort(url: String) async throws -> ShortClassification {
        try await send(Endpoint(method: "POST", path: "/is-short", body: encode(URLBody(url: url)), isIdempotent: true))
    }

    /// Tells whether a Spotify show has any video episode (`GET /spotify/show/{id}/hasVideo`).
    ///
    /// - Parameter showID: The base62 show ID from the show URL.
    public func spotifyShowHasVideo(showID: String) async throws -> SpotifyShowVideoAvailability {
        let segment = try pathSegment(showID, name: "showID")
        return try await send(Endpoint(method: "GET", path: "/spotify/show/\(segment)/hasVideo", isIdempotent: true))
    }

    // MARK: - Usage

    /// Reads the usage statistics of the key (`GET /usage`).
    public func getUsage() async throws -> Usage {
        try await send(Endpoint(method: "GET", path: "/usage", isIdempotent: true))
    }

    // MARK: - Request execution

    private struct URLBody: Encodable { let url: String }
    private struct RenameBody: Encodable { let renames: [BatchRename] }
    private struct DeleteFileBody: Encodable { let storage: InlineStorage }

    private func encode<T: Encodable>(_ value: T) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        do {
            return try encoder.encode(value)
        } catch {
            throw TornadoError.invalidArgument("request body could not be encoded: \(error)")
        }
    }

    private func send<T: Decodable>(_ endpoint: Endpoint) async throws -> T {
        let (data, response) = try await execute(endpoint)
        do {
            return try JSONDecoder().decode(T.self, from: data)
        } catch {
            throw TornadoError.decoding(DecodingFailure(
                expectedType: String(describing: T.self),
                statusCode: response.statusCode,
                method: endpoint.method,
                path: endpoint.path,
                reason: String(describing: error)))
        }
    }

    private func makeRequest(_ endpoint: Endpoint) throws -> URLRequest {
        var base = configuration.baseURL.absoluteString
        while base.hasSuffix("/") { base.removeLast() }
        guard var components = URLComponents(string: base + endpoint.path) else {
            throw TornadoError.invalidArgument("invalid base URL")
        }
        if !endpoint.queryItems.isEmpty { components.queryItems = endpoint.queryItems }
        guard let url = components.url else { throw TornadoError.invalidArgument("invalid base URL") }

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: configuration.requestTimeout)
        #if canImport(FoundationNetworking)
        // On Linux, the timeout given to the initializer is ignored, and only whole seconds are read.
        request.timeoutInterval = max(1, min(configuration.requestTimeout.rounded(.up), 1_000_000))
        #endif
        request.httpMethod = endpoint.method
        request.setValue(apiKey.value, forHTTPHeaderField: "x-api-key")
        request.setValue(TornadoClient.userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body = endpoint.body {
            request.httpBody = body
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        return request
    }

    /// Sends the request, retrying according to the retry policy. Returns only 2xx responses.
    private func execute(_ endpoint: Endpoint) async throws -> (Data, HTTPURLResponse) {
        let request = try makeRequest(endpoint)
        var attempt = 0
        while true {
            try Task.checkCancellation()
            let outcome: Result<(Data, HTTPURLResponse), Error>
            do {
                outcome = .success(try await session.tornadoData(for: request))
            } catch {
                outcome = .failure(error)
            }

            switch outcome {
            case .success(let (data, response)):
                if (200..<300).contains(response.statusCode) { return (data, response) }
                let error = TornadoAPIError(response: response, data: data, method: endpoint.method,
                                            path: endpoint.path, secret: apiKey.value)
                guard let delay = retryDelay(after: error, endpoint: endpoint, attempt: attempt) else {
                    throw TornadoError.api(error)
                }
                try await environment.sleep(delay)

            case .failure(let error):
                if error is CancellationError { throw error }
                let urlError = URLError.from(error)
                if urlError.code == .cancelled && Task.isCancelled { throw CancellationError() }
                guard let delay = retryDelay(after: urlError, endpoint: endpoint, attempt: attempt) else {
                    throw TornadoError.network(urlError)
                }
                try await environment.sleep(delay)
            }
            attempt += 1
        }
    }

    private func retryDelay(after error: TornadoAPIError, endpoint: Endpoint, attempt: Int) -> TimeInterval? {
        let policy = configuration.retryPolicy
        guard attempt < policy.maxRetries, error.isRetryable else { return nil }
        // A gateway in front of the API can also send retry advice, on a 5xx that follows a created job.
        let refusedBeforeCreation = error.statusCode == 429 || (error.statusCode == 503 && error.retryAfter != nil)
        guard endpoint.isIdempotent || refusedBeforeCreation || policy.retryJobCreationOnAmbiguousFailure else {
            return nil
        }
        if let advised = error.retryAfter {
            return advised <= policy.maxDelay ? advised : nil
        }
        return policy.backoff(attempt: attempt)
    }

    private func retryDelay(after error: URLError, endpoint: Endpoint, attempt: Int) -> TimeInterval? {
        let policy = configuration.retryPolicy
        guard attempt < policy.maxRetries else { return nil }
        switch error.code {
        case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .notConnectedToInternet:
            // The request never reached the server.
            return policy.backoff(attempt: attempt)
        case .timedOut, .networkConnectionLost:
            // The request may have been processed.
            guard endpoint.isIdempotent || policy.retryJobCreationOnAmbiguousFailure else { return nil }
            return policy.backoff(attempt: attempt)
        #if canImport(FoundationNetworking)
        case .badServerResponse, .unknown:
            // How Linux reports a connection dropped before or during the response.
            guard endpoint.isIdempotent || policy.retryJobCreationOnAmbiguousFailure else { return nil }
            return policy.backoff(attempt: attempt)
        #endif
        default:
            return nil
        }
    }
}

extension TornadoClient: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "TornadoClient(baseURL: \(configuration.baseURL.absoluteString))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror {
        Mirror(self, children: ["baseURL": configuration.baseURL, "apiKey": Redaction.marker], displayStyle: .class)
    }
}
