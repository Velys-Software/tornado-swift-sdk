import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Errors thrown by ``TornadoClient``.
///
/// Task cancellation is reported as `CancellationError`, not as a `TornadoError`.
public enum TornadoError: Error, Sendable {
    /// The API answered with a non-2xx status.
    case api(TornadoAPIError)
    /// No complete HTTP response was received (DNS, TLS, connection, timeout), or a wait
    /// reached its deadline before any status could be read.
    case network(URLError)
    /// A 2xx response could not be decoded into the expected type. For a request that creates
    /// jobs, the creation is confirmed but the job ID is lost: do not send it again.
    case decoding(DecodingFailure)
    /// ``TornadoClient/waitForJob(id:pollInterval:timeout:)`` reached its deadline.
    /// Carries the last job state read.
    case jobWaitTimedOut(lastKnown: Job, timeout: TimeInterval)
    /// ``TornadoClient/waitForBatch(id:pollInterval:timeout:)`` reached its deadline.
    /// Carries the last batch state read.
    case batchWaitTimedOut(lastKnown: Batch, timeout: TimeInterval)
    /// An argument was rejected before any request was sent.
    case invalidArgument(String)

    /// The HTTP error, when this is ``api(_:)``.
    public var apiError: TornadoAPIError? {
        if case .api(let error) = self { return error }
        return nil
    }
}

extension TornadoError: LocalizedError, CustomStringConvertible {
    public var errorDescription: String? { description }

    public var description: String {
        switch self {
        case .api(let error):
            return error.description
        case .network(let error):
            return "Tornado API network error (\(error.code.rawValue)): \(error.localizedDescription)"
        case .decoding(let failure):
            return failure.description
        case .jobWaitTimedOut(let job, let timeout):
            return "Job \(job.id) did not reach a final status within \(timeout) s (last status: \(job.status))"
        case .batchWaitTimedOut(let batch, let timeout):
            return "Batch \(batch.id) did not finish within \(timeout) s (last status: \(batch.status))"
        case .invalidArgument(let message):
            return "Invalid argument: \(message)"
        }
    }
}

/// A non-2xx response from the API.
public struct TornadoAPIError: Error, Sendable, Hashable {
    /// HTTP status code.
    public let statusCode: Int
    /// Machine-readable code: the JSON `error` field when it is a stable identifier
    /// such as `rate_limit_exceeded` or `budget_paused`. `nil` when `error` is a sentence
    /// or the body is not JSON.
    public let code: String?
    /// Human-readable explanation: the JSON `message` field, else the `error` field,
    /// else the plain-text body, else the HTTP reason phrase.
    public let message: String
    /// Seconds to wait before retrying, from the `Retry-After` header or the JSON `retry_after` field.
    public let retryAfter: TimeInterval?
    /// The JSON body, when it was a JSON object (gives access to fields such as
    /// `billing_url`, `hint` or `limit_gb`).
    public let body: [String: JSONValue]?
    /// The body as text, truncated to 4 KiB.
    public let rawBody: String?
    /// HTTP method of the failed request.
    public let method: String
    /// Path of the failed request, for example `/jobs/550e8400-…`.
    public let path: String

    /// The raw JSON `error` field.
    public var errorField: String? { body?["error"]?.stringValue }

    /// `true` for `429` and `5xx`.
    public var isRetryable: Bool { statusCode == 429 || (500...599).contains(statusCode) }

    public init(statusCode: Int, code: String?, message: String, retryAfter: TimeInterval?,
                body: [String: JSONValue]?, rawBody: String?, method: String, path: String) {
        self.statusCode = statusCode
        self.code = code
        self.message = message
        self.retryAfter = retryAfter
        self.body = body
        self.rawBody = rawBody
        self.method = method
        self.path = path
    }

    /// Builds the error from a response. Any occurrence of `secret` (the API key) is
    /// removed from the stored text.
    init(response: HTTPURLResponse, data: Data, method: String, path: String, secret: String,
         now: Date = Date()) {
        let redact: (String) -> String = { text in
            secret.isEmpty ? text : text.replacingOccurrences(of: secret, with: Redaction.marker)
        }

        var object: [String: JSONValue]?
        if let parsed = try? JSONDecoder().decode(JSONValue.self, from: data),
           case .object(let members) = parsed.redacting(secret) {
            object = members
        }

        // Redacted before the cut, which could otherwise keep the start of the secret.
        let text = String(decoding: redact(String(decoding: data, as: UTF8.self)).utf8.prefix(4096), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let rawBody = text.isEmpty ? nil : text

        let errorField = object?["error"]?.stringValue
        let messageField = object?["message"]?.stringValue
        let plainText = (object == nil && rawBody != "null") ? rawBody : nil

        let reason = HTTPURLResponse.localizedString(forStatusCode: response.statusCode)
        let message = [messageField, errorField, plainText]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? "HTTP \(response.statusCode) \(reason)"

        let headerRetry = response.value(forHTTPHeaderField: "Retry-After")
            .flatMap { RetryAfter.parse($0, now: now) }
        let bodyRetry = object?["retry_after"]?.doubleValue

        self.init(
            statusCode: response.statusCode,
            code: errorField.flatMap { TornadoAPIError.isStableCode($0) ? $0 : nil },
            message: message,
            retryAfter: headerRetry ?? bodyRetry,
            body: object,
            rawBody: rawBody,
            method: method,
            path: path
        )
    }

    /// A stable code is a lowercase identifier: letters, digits and underscores.
    static func isStableCode(_ value: String) -> Bool {
        guard let first = value.unicodeScalars.first, ("a"..."z").contains(first) else { return false }
        return value.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) || $0 == "_" }
    }
}

extension TornadoAPIError: LocalizedError, CustomStringConvertible {
    public var errorDescription: String? { description }

    public var description: String {
        let codePart = code.map { " [\($0)]" } ?? ""
        return "Tornado API error \(statusCode)\(codePart) on \(method) \(path): \(message)"
    }
}

/// A 2xx response whose body did not match the expected type.
public struct DecodingFailure: Error, Sendable, Hashable, CustomStringConvertible {
    /// Name of the expected type.
    public let expectedType: String
    public let statusCode: Int
    public let method: String
    public let path: String
    /// Explanation from the decoder.
    public let reason: String

    public var description: String {
        "Could not decode \(expectedType) from the response to \(method) \(path) (HTTP \(statusCode)): \(reason)"
    }
}

/// Parsing of the `Retry-After` header: delay in seconds or HTTP date.
enum RetryAfter {
    static func parse(_ value: String, now: Date) -> TimeInterval? {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        if let seconds = Double(trimmed), seconds.isFinite {
            return max(0, seconds)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        guard let date = formatter.date(from: trimmed) else { return nil }
        return max(0, date.timeIntervalSince(now))
    }
}
