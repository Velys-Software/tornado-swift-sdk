import Foundation

/// Settings of a ``TornadoClient``.
public struct TornadoConfiguration: Sendable {
    /// `https://api.tornadoapi.io`
    public static let defaultBaseURL = URL(string: "https://api.tornadoapi.io")!

    /// API base URL.
    public var baseURL: URL
    /// Longest time without any data during one HTTP attempt, in seconds. Default: 60.
    ///
    /// On Linux, rounded up to a whole number of seconds, at least 1.
    public var requestTimeout: TimeInterval
    /// Automatic retries on `429`, `5xx` and connection failures.
    public var retryPolicy: RetryPolicy

    public init(
        baseURL: URL = TornadoConfiguration.defaultBaseURL,
        requestTimeout: TimeInterval = 60,
        retryPolicy: RetryPolicy = RetryPolicy()
    ) {
        self.baseURL = baseURL
        self.requestTimeout = requestTimeout
        self.retryPolicy = retryPolicy
    }
}

/// When and how long the client waits before sending a request again.
///
/// - A `429` is retried for every request. A `Retry-After` header (or a `retry_after`
///   field in the JSON body) is used as the wait; otherwise the wait grows exponentially.
/// - A `5xx` is retried for every request, except the three that create jobs
///   (`POST /jobs`, `POST /jobs/bulk`, `POST /jobs/{id}/retry`): the documentation warns
///   that a `5xx` can follow a recorded write, so those are retried only after a `503` that
///   carries retry advice, or when ``retryJobCreationOnAmbiguousFailure`` is `true`.
/// - A connection that could not be opened is retried for every request. A timeout or
///   a dropped connection is retried except for job creation (same opt-in).
/// - A job creation confirmed by a 2xx status is never sent again, even if its body is cut.
/// - A wait longer than ``maxDelay`` is not performed: the error is thrown instead,
///   with ``TornadoAPIError/retryAfter`` set.
public struct RetryPolicy: Sendable, Hashable {
    /// Retries after the first attempt. `0` disables retries. Default: 3.
    public var maxRetries: Int
    /// Wait before the first retry when the server gives no advice, in seconds. Default: 0.5.
    public var initialDelay: TimeInterval
    /// Factor applied to the wait after each retry. Default: 2.
    public var multiplier: Double
    /// Longest wait accepted, in seconds. Default: 60.
    public var maxDelay: TimeInterval
    /// Randomize computed waits between 50 % and 100 % of their value. Default: `true`.
    public var jitter: Bool
    /// Also retry job-creating requests after any other `5xx` or after a timeout.
    /// A duplicate job can result if the first attempt was recorded. Default: `false`.
    public var retryJobCreationOnAmbiguousFailure: Bool

    public init(
        maxRetries: Int = 3,
        initialDelay: TimeInterval = 0.5,
        multiplier: Double = 2,
        maxDelay: TimeInterval = 60,
        jitter: Bool = true,
        retryJobCreationOnAmbiguousFailure: Bool = false
    ) {
        self.maxRetries = maxRetries
        self.initialDelay = initialDelay
        self.multiplier = multiplier
        self.maxDelay = maxDelay
        self.jitter = jitter
        self.retryJobCreationOnAmbiguousFailure = retryJobCreationOnAmbiguousFailure
    }

    /// No automatic retry.
    public static let none = RetryPolicy(maxRetries: 0)

    /// Computed wait before retry number `attempt + 1` (attempt starts at 0).
    func backoff(attempt: Int) -> TimeInterval {
        let base = initialDelay * pow(multiplier, Double(attempt))
        let capped = min(maxDelay, max(0, base))
        return jitter ? capped * Double.random(in: 0.5...1.0) : capped
    }
}
