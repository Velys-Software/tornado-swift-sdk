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
    // @unchecked: every stored property is immutable and thread-safe.

    /// Version of this SDK.
    public static let version = "0.1.1"
    /// `User-Agent` sent with every request. The API's edge protection refuses requests
    /// without a recognizable user agent.
    public static let userAgent = "tornado-sdk-swift/\(version)"

    /// Settings of this client.
    public let configuration: TornadoConfiguration

    private let apiKey: APIKey
    private let transport: Transport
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
        self.transport = Transport(sessionConfiguration ?? .ephemeral)
    }

    // MARK: - Jobs

    /// Creates a job (`POST /jobs`).
    ///
    /// A playlist, channel or Spotify show URL creates a batch: the result is then
    /// ``CreateJobResult/batch(_:)``. This request is not retried after an ambiguous
    /// failure unless ``RetryPolicy/retryJobCreationOnAmbiguousFailure`` is set.
    ///
    /// Listing a large playlist, channel or show can take minutes: use a client with a long
    /// ``TornadoConfiguration/requestTimeout``. After a timeout or a `5xx`, the batch may
    /// still be created: look for its jobs with ``listJobs(limit:offset:status:)`` before
    /// sending the request again.
    public func createJob(_ request: CreateJobRequest) async throws -> CreateJobResult {
        try await send(creation(request))
    }

    /// Same request as ``createJob(_:)``, with the notice that the API can add to its answer.
    public func createJobWithNotice(_ request: CreateJobRequest) async throws -> JobCreation {
        try await send(creation(request))
    }

    private func creation(_ request: CreateJobRequest) throws -> Endpoint {
        Endpoint(method: "POST", path: "/jobs", body: try encode(request), repetition: .createsJobs)
    }

    /// Creates a job for `url` with the default options (`POST /jobs`).
    public func createJob(url: String) async throws -> CreateJobResult {
        try await createJob(CreateJobRequest(url: url))
    }

    /// Reads a job (`GET /jobs/{id}`).
    public func getJob(id: String) async throws -> Job {
        let segment = try pathSegment(id, name: "id")
        return try await send(Endpoint(method: "GET", path: "/jobs/\(segment)", repetition: .harmless))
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
        return try await send(Endpoint(method: "GET", path: "/jobs", queryItems: query, repetition: .harmless))
    }

    /// Cancels a queued or in-flight job (`DELETE /jobs/{id}`).
    ///
    /// An in-flight job answers `cancelling`: poll it to read its final status.
    public func cancelJob(id: String) async throws -> CancelJobResult {
        let segment = try pathSegment(id, name: "id")
        do {
            return try await send(Endpoint(method: "DELETE", path: "/jobs/\(segment)", repetition: .refused))
        } catch let repeated as RefusedRepetition {
            // The API also refuses to cancel a job that the first attempt has just cancelled.
            let job = try? await getJob(id: id)
            try Task.checkCancellation()
            guard let job, job.status == .cancelled else { throw TornadoError.api(repeated.refusal) }
            return CancelJobResult(message: nil, jobID: job.id, status: .cancelled)
        }
    }

    /// Creates a new job from a `Failed`, `Warning` or client-`Cancelled` job
    /// (`POST /jobs/{id}/retry`). Cookies sent with the original job are not reused.
    public func retryJob(id: String) async throws -> RetryJobResult {
        let segment = try pathSegment(id, name: "id")
        return try await send(Endpoint(method: "POST", path: "/jobs/\(segment)/retry", repetition: .createsJobs))
    }

    /// Deletes a job's delivered file, or all files of a multi-clip job (`DELETE /jobs/{id}/file`).
    ///
    /// - Parameter storage: For jobs created with inline S3-compatible storage, the same
    ///   `storage` block as at creation, with credentials allowed to delete.
    ///   `nil` for jobs delivered to a saved destination.
    public func deleteJobFile(id: String, storage: InlineStorage? = nil) async throws -> DeleteJobFileResult {
        let segment = try pathSegment(id, name: "id")
        let body = try storage.map { try encode(DeleteFileBody(storage: $0)) }
        do {
            return try await send(Endpoint(method: "DELETE", path: "/jobs/\(segment)/file", body: body, repetition: .refused))
        } catch let repeated as RefusedRepetition {
            // "No file to delete" can mean that the first attempt has just deleted it.
            throw repeated.first
        }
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
    ///   If no status could be read before it, ``TornadoError/network(_:)`` with the code
    ///   `timedOut` and the last failure as its underlying error.
    public func waitForJob(id: String, pollInterval: TimeInterval = 3, timeout: TimeInterval = 600) async throws -> Job {
        let segment = try pathSegment(id, name: "id")
        return try await poll(Endpoint(method: "GET", path: "/jobs/\(segment)", repetition: .harmless),
                              interval: pollInterval, timeout: timeout,
                              isFinal: { (job: Job) in job.status.isFinal },
                              timedOut: { .jobWaitTimedOut(lastKnown: $0, timeout: timeout) })
    }

    // MARK: - Bulk

    /// Creates up to 100 jobs sharing the same options (`POST /jobs/bulk`).
    ///
    /// This request is not retried after an ambiguous failure unless
    /// ``RetryPolicy/retryJobCreationOnAmbiguousFailure`` is set.
    public func createBulkJobs(_ request: BulkJobRequest) async throws -> BulkJobResult {
        try await send(Endpoint(method: "POST", path: "/jobs/bulk", body: encode(request), repetition: .createsJobs))
    }

    // MARK: - Batches

    /// Reads a playlist, channel or Spotify show batch (`GET /batch/{id}`).
    ///
    /// The `batch_id` of a bulk request is not a batch resource.
    public func getBatch(id: String) async throws -> Batch {
        let segment = try pathSegment(id, name: "id")
        return try await send(Endpoint(method: "GET", path: "/batch/\(segment)", repetition: .harmless))
    }

    /// Renames jobs of a paused batch (`PATCH /batch/{id}/jobs`).
    public func renameBatchJobs(id: String, renames: [BatchRename]) async throws -> BatchRenameResult {
        let segment = try pathSegment(id, name: "id")
        let body = try encode(RenameBody(renames: renames))
        return try await send(Endpoint(method: "PATCH", path: "/batch/\(segment)/jobs", body: body, repetition: .harmless))
    }

    /// Starts a paused batch (`POST /batch/{id}/start`). Repeating the call is
    /// documented as safe: children already started are not republished.
    public func startBatch(id: String) async throws -> BatchStartResult {
        let segment = try pathSegment(id, name: "id")
        return try await send(Endpoint(method: "POST", path: "/batch/\(segment)/start", repetition: .harmless))
    }

    /// Polls a batch until it is finished, then returns it.
    ///
    /// - Parameters:
    ///   - pollInterval: Seconds between two reads. Default: 10.
    ///   - timeout: Longest total wait, in seconds. Default: 3600.
    /// - Throws: ``TornadoError/batchWaitTimedOut(lastKnown:timeout:)`` when the deadline passes.
    ///   If no status could be read before it, ``TornadoError/network(_:)`` with the code
    ///   `timedOut` and the last failure as its underlying error.
    public func waitForBatch(id: String, pollInterval: TimeInterval = 10, timeout: TimeInterval = 3600) async throws -> Batch {
        let segment = try pathSegment(id, name: "id")
        return try await poll(Endpoint(method: "GET", path: "/batch/\(segment)", repetition: .harmless),
                              interval: pollInterval, timeout: timeout,
                              isFinal: { (batch: Batch) in batch.isFinished },
                              timedOut: { .batchWaitTimedOut(lastKnown: $0, timeout: timeout) })
    }

    // MARK: - Metadata

    /// Extracts metadata without downloading (`POST /metadata`).
    public func getMetadata(url: String) async throws -> VideoMetadata {
        try await send(Endpoint(method: "POST", path: "/metadata", body: encode(URLBody(url: url)), repetition: .harmless))
    }

    /// Classifies a YouTube URL as a Short, a regular video or a live stream (`POST /is-short`).
    public func isShort(url: String) async throws -> ShortClassification {
        try await send(Endpoint(method: "POST", path: "/is-short", body: encode(URLBody(url: url)), repetition: .harmless))
    }

    /// Tells whether a Spotify show has any video episode (`GET /spotify/show/{id}/hasVideo`).
    ///
    /// - Parameter showID: The base62 show ID from the show URL.
    public func spotifyShowHasVideo(showID: String) async throws -> SpotifyShowVideoAvailability {
        let segment = try pathSegment(showID, name: "showID")
        return try await send(Endpoint(method: "GET", path: "/spotify/show/\(segment)/hasVideo", repetition: .harmless))
    }

    // MARK: - Usage

    /// Reads the usage statistics of the key (`GET /usage`).
    public func getUsage() async throws -> Usage {
        try await send(Endpoint(method: "GET", path: "/usage", repetition: .harmless))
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

    private func send<T: Decodable>(_ endpoint: Endpoint, deadline: TimeInterval? = nil) async throws -> T {
        let success = try await execute(endpoint, deadline: deadline)
        do {
            return try JSONDecoder().decode(T.self, from: success.body.get())
        } catch {
            let consequence = endpoint.repetition == .createsJobs
                ? "the API confirmed the creation, but the job ID was lost; look for the job with listJobs before sending again: "
                : ""
            throw TornadoError.decoding(DecodingFailure(
                expectedType: String(describing: T.self),
                statusCode: success.statusCode,
                method: endpoint.method,
                path: endpoint.path,
                reason: consequence + String(describing: error)))
        }
    }

    /// Reads `endpoint` until `isFinal`, for `timeout` seconds at most, last read included.
    private func poll<State: Decodable>(
        _ endpoint: Endpoint, interval: TimeInterval, timeout: TimeInterval,
        isFinal: (State) -> Bool, timedOut: (State) -> TornadoError
    ) async throws -> State {
        let deadline = environment.now() + max(0, timeout)
        var last: State?
        while true {
            let state: State
            do {
                state = try await send(endpoint, deadline: deadline)
            } catch let reached as DeadlineReached {
                if let last { throw timedOut(last) }
                throw TornadoError.network(URLError(.timedOut, userInfo: [
                    NSLocalizedDescriptionKey: "\(endpoint.path) could not be read within \(timeout) s: \(reached.lastFailure)",
                    NSUnderlyingErrorKey: reached.lastFailure,
                ]))
            }
            if isFinal(state) { return state }
            last = state
            let remaining = deadline - environment.now()
            guard remaining > 0 else { throw timedOut(state) }
            try await environment.sleep(min(max(0, interval), remaining))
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

    /// A 2xx response. The body is a failure when a confirmed creation was cut.
    private struct Success {
        let statusCode: Int
        let body: Result<Data, URLError>
    }

    /// The API refused with a `400` a request that an earlier attempt may have carried out.
    private struct RefusedRepetition: Error {
        let first: TornadoError
        let refusal: TornadoAPIError
    }

    /// The deadline of a wait left no time for another attempt.
    private struct DeadlineReached: Error {
        let lastFailure: TornadoError
    }

    /// Sends the request, retrying according to the retry policy. Returns only 2xx responses.
    ///
    /// - Parameter deadline: Time after which no attempt starts or goes on.
    private func execute(_ endpoint: Endpoint, deadline: TimeInterval?) async throws -> Success {
        let request = try makeRequest(endpoint)
        // On Linux, libcurl sends a request again by itself when a connection already used drops
        // before the answer. A new connection is the only way to prevent it.
        let needsUnusedConnection = endpoint.repetition != .harmless
        var firstAmbiguousFailure: TornadoError?
        var attempt = 0
        while true {
            try Task.checkCancellation()
            // At least one second, so that the read made at the deadline can finish.
            let limit = deadline.map { max(1, $0 - environment.now()) }
            let failure: TornadoError
            let delay: TimeInterval?
            let mayHaveBeenProcessed: Bool
            do {
                let (data, response) = try await (needsUnusedConnection ? transport.unused() : transport)
                    .send(request, limit: limit)
                if (200..<300).contains(response.statusCode) {
                    return Success(statusCode: response.statusCode, body: .success(data))
                }
                let error = TornadoAPIError(response: response, data: data, method: endpoint.method,
                                            path: endpoint.path, secret: apiKey.value)
                if endpoint.repetition == .refused, error.statusCode == 400, let first = firstAmbiguousFailure {
                    throw RefusedRepetition(first: first, refusal: error)
                }
                failure = .api(error)
                delay = retryDelay(after: error, endpoint: endpoint, attempt: attempt)
                mayHaveBeenProcessed = error.statusCode >= 500
            } catch let attemptFailure as AttemptFailure {
                let error = attemptFailure.error
                if Task.isCancelled, error.code == .cancelled { throw CancellationError() }
                if endpoint.repetition == .createsJobs, let status = attemptFailure.statusCode, (200..<300).contains(status) {
                    return Success(statusCode: status, body: .failure(error))
                }
                failure = .network(error)
                if attemptFailure.limitReached { throw DeadlineReached(lastFailure: failure) }
                delay = retryDelay(after: error, endpoint: endpoint, attempt: attempt)
                mayHaveBeenProcessed = !error.isBeforeSending
            }
            guard let delay else { throw failure }
            if let deadline, environment.now() + delay > deadline { throw DeadlineReached(lastFailure: failure) }
            if mayHaveBeenProcessed, firstAmbiguousFailure == nil { firstAmbiguousFailure = failure }
            try await environment.sleep(delay)
            attempt += 1
        }
    }

    private func retryDelay(after error: TornadoAPIError, endpoint: Endpoint, attempt: Int) -> TimeInterval? {
        let policy = configuration.retryPolicy
        guard attempt < policy.maxRetries, error.isRetryable else { return nil }
        // A gateway in front of the API can also send retry advice, on a 5xx that follows a created job.
        let refusedBeforeCreation = error.statusCode == 429 || (error.statusCode == 503 && error.retryAfter != nil)
        guard endpoint.repetition != .createsJobs || refusedBeforeCreation || policy.retryJobCreationOnAmbiguousFailure else {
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
        if error.isBeforeSending { return policy.backoff(attempt: attempt) }
        switch error.code {
        case .timedOut, .networkConnectionLost: break
        #if canImport(FoundationNetworking)
        // How Linux reports a connection dropped before or during the response.
        case .badServerResponse, .unknown: break
        #endif
        default: return nil
        }
        // The request may have been processed.
        guard endpoint.repetition != .createsJobs || policy.retryJobCreationOnAmbiguousFailure else { return nil }
        return policy.backoff(attempt: attempt)
    }
}

extension TornadoClient: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    public var description: String { "TornadoClient(baseURL: \(configuration.baseURL.absoluteString))" }
    public var debugDescription: String { description }
    public var customMirror: Mirror {
        Mirror(self, children: ["baseURL": configuration.baseURL, "apiKey": Redaction.marker], displayStyle: .class)
    }
}
