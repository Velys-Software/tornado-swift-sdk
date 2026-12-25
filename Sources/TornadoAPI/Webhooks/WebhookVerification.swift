import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// Verification and decoding of Tornado webhooks.
///
/// Two checks are documented:
///
/// - **Simple key** (organization endpoints created in the dashboard): accept a request
///   only when its `X-Tornado-Webhook-Key` header matches the key saved at creation.
///   Use ``isValidKey(in:expected:)``. Works on every platform.
/// - **HMAC signature** (per-job `webhook_url`, when signing is enabled for your key):
///   the `X-Tornado-Signature` header has the form `t=<unix-seconds>,v1=<hex-hmac>`,
///   and must be checked against the raw request body with a replay window.
///   Use ``verifySignature(payload:headers:secret:tolerance:hmac:signedContent:now:)``.
///   The public documentation does not state the digest algorithm or the exact bytes
///   that are signed, so both are parameters: take them from the signing contract
///   of your webhook family.
public enum TornadoWebhook {
    /// Header carrying the simple key of an organization endpoint.
    public static let keyHeaderName = "X-Tornado-Webhook-Key"
    /// Header carrying the HMAC signature of a media-job webhook.
    public static let signatureHeaderName = "X-Tornado-Signature"

    /// Finds the `X-Tornado-Webhook-Key` header, whatever the case of its name, and checks it
    /// like ``isValidKey(_:expected:)``.
    ///
    /// - Parameters:
    ///   - headers: All the headers of the request.
    ///   - expected: The key shown once when the endpoint was created.
    public static func isValidKey(in headers: [String: String], expected: String) -> Bool {
        isValidKey(value(of: keyHeaderName, in: headers), expected: expected)
    }

    /// Checks the value of an `X-Tornado-Webhook-Key` header in constant time.
    ///
    /// - Parameters:
    ///   - received: The header value, or `nil` when the header is missing.
    ///   - expected: The key shown once when the endpoint was created.
    /// - Returns: `false` when the header is missing, when `expected` is empty, or when
    ///   the values differ.
    public static func isValidKey(_ received: String?, expected: String) -> Bool {
        guard let received, !expected.isEmpty else { return false }
        return constantTimeEquals(Array(received.utf8), Array(expected.utf8))
    }

    /// Parses an `X-Tornado-Signature` header of the form `t=<unix-seconds>,v1=<hex-hmac>`.
    ///
    /// Several `v1` entries are accepted; any of them can match.
    public static func parseSignatureHeader(_ value: String) throws -> WebhookSignature {
        var timestamp: String?
        var signatures: [String] = []
        for part in value.split(separator: ",") {
            let pair = part.split(separator: "=", maxSplits: 1).map {
                $0.trimmingCharacters(in: .whitespaces)
            }
            guard pair.count == 2 else { continue }
            switch pair[0] {
            case "t": timestamp = pair[1]
            case "v1": signatures.append(pair[1])
            default: continue
            }
        }
        guard let rawTimestamp = timestamp, let seconds = Int64(rawTimestamp), !signatures.isEmpty else {
            throw WebhookVerificationError.malformedHeader
        }
        return WebhookSignature(timestamp: seconds, rawTimestamp: rawTimestamp, signatures: signatures)
    }

    /// Finds the `X-Tornado-Signature` header, whatever the case of its name, and verifies it
    /// like ``verifySignature(payload:header:secret:tolerance:hmac:signedContent:now:)``.
    ///
    /// - Parameter headers: All the headers of the request.
    /// - Throws: ``WebhookVerificationError``.
    public static func verifySignature(
        payload: Data,
        headers: [String: String],
        secret: Data,
        tolerance: TimeInterval,
        hmac: WebhookHMAC,
        signedContent: (_ rawTimestamp: String, _ payload: Data) -> Data,
        now: Date = Date()
    ) throws {
        try verifySignature(payload: payload, header: value(of: signatureHeaderName, in: headers), secret: secret,
                            tolerance: tolerance, hmac: hmac, signedContent: signedContent, now: now)
    }

    /// Verifies the value of an `X-Tornado-Signature` header of a media-job webhook.
    ///
    /// Call it with the exact bytes received, before parsing the JSON.
    ///
    /// - Parameters:
    ///   - payload: The raw request body.
    ///   - header: The `X-Tornado-Signature` value, or `nil` when missing (always rejected).
    ///   - secret: The signing secret, as bytes. An empty secret is always rejected.
    ///   - tolerance: Your accepted replay window, in seconds. A timestamp further than
    ///     this from `now`, in either direction, is rejected.
    ///   - hmac: The HMAC function of your signing contract. On Apple platforms, use
    ///     ``WebhookHMAC/sha256`` and its siblings; on Linux, see ``WebhookHMAC``.
    ///   - signedContent: Builds the signed bytes from the header's raw `t` value and
    ///     the body, as described by your signing contract.
    ///   - now: Current time. Default: `Date()`.
    /// - Throws: ``WebhookVerificationError``.
    public static func verifySignature(
        payload: Data,
        header: String?,
        secret: Data,
        tolerance: TimeInterval,
        hmac: WebhookHMAC,
        signedContent: (_ rawTimestamp: String, _ payload: Data) -> Data,
        now: Date = Date()
    ) throws {
        guard let header, !header.isEmpty else { throw WebhookVerificationError.missingSignature }
        let signature = try parseSignatureHeader(header)
        // Anyone can compute an HMAC whose key is empty.
        guard !secret.isEmpty else { throw WebhookVerificationError.signatureMismatch }

        let expected = Array(hmac.compute(secret, signedContent(signature.rawTimestamp, payload)))
        let matches = signature.signatures.contains { candidate in
            guard let bytes = hexBytes(candidate) else { return false }
            return constantTimeEquals(bytes, expected)
        }
        guard matches else { throw WebhookVerificationError.signatureMismatch }

        let age = now.timeIntervalSince1970 - TimeInterval(signature.timestamp)
        guard abs(age) <= tolerance else { throw WebhookVerificationError.timestampOutsideTolerance }
    }

    /// Decodes the JSON body of a media-job webhook (`webhook_url`).
    public static func decodeEvent(_ payload: Data) throws -> WebhookEvent {
        try JSONDecoder().decode(WebhookEvent.self, from: payload)
    }

    /// Decodes the JSON body of an organization endpoint event.
    public static func decodeOrganizationEvent(_ payload: Data) throws -> OrganizationWebhookEvent {
        try JSONDecoder().decode(OrganizationWebhookEvent.self, from: payload)
    }

    /// `nil` when the header is missing, or present in several cases with different values.
    private static func value(of name: String, in headers: [String: String]) -> String? {
        let values = Set(headers.filter { $0.key.caseInsensitiveCompare(name) == .orderedSame }.values)
        return values.count == 1 ? values.first : nil
    }

    static func constantTimeEquals(_ lhs: [UInt8], _ rhs: [UInt8]) -> Bool {
        guard lhs.count == rhs.count else { return false }
        var difference: UInt8 = 0
        for index in lhs.indices {
            difference |= lhs[index] ^ rhs[index]
        }
        return difference == 0
    }

    static func hexBytes(_ hex: String) -> [UInt8]? {
        let digits = Array(hex.utf8)
        guard !digits.isEmpty, digits.count % 2 == 0 else { return nil }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(digits.count / 2)
        var index = 0
        while index < digits.count {
            guard let high = nibble(digits[index]), let low = nibble(digits[index + 1]) else { return nil }
            bytes.append(high << 4 | low)
            index += 2
        }
        return bytes
    }

    private static func nibble(_ digit: UInt8) -> UInt8? {
        switch digit {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): return digit - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): return digit - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): return digit - UInt8(ascii: "A") + 10
        default: return nil
        }
    }
}

/// A parsed `X-Tornado-Signature` header.
public struct WebhookSignature: Sendable, Hashable {
    /// The `t` value, Unix seconds.
    public let timestamp: Int64
    /// The `t` value exactly as received.
    public let rawTimestamp: String
    /// The `v1` values, hex-encoded.
    public let signatures: [String]
}

/// Reasons a webhook signature is rejected.
public enum WebhookVerificationError: Error, Sendable, Hashable {
    /// The `X-Tornado-Signature` header is missing or empty.
    case missingSignature
    /// The header does not have the form `t=<unix-seconds>,v1=<hex-hmac>`.
    case malformedHeader
    /// No `v1` value matches the expected HMAC.
    case signatureMismatch
    /// The signature is valid but its timestamp is outside the replay window.
    case timestampOutsideTolerance
}

/// An HMAC function: `(key, message) -> authentication code`.
///
/// On Apple platforms, CryptoKit provides ``sha256``, ``sha384`` and ``sha512``.
/// CryptoKit does not exist on Linux: add `swift-crypto` (module `Crypto`, same API)
/// to your own package and pass, for example:
///
/// ```swift
/// import Crypto
/// let hmac = WebhookHMAC { key, message in
///     Data(HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: key)))
/// }
/// ```
public struct WebhookHMAC: Sendable {
    public let compute: @Sendable (_ key: Data, _ message: Data) -> Data

    public init(_ compute: @escaping @Sendable (_ key: Data, _ message: Data) -> Data) {
        self.compute = compute
    }

    #if canImport(CryptoKit)
    /// HMAC-SHA256 from CryptoKit.
    public static let sha256 = WebhookHMAC { key, message in
        Data(HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: key)))
    }

    /// HMAC-SHA384 from CryptoKit.
    public static let sha384 = WebhookHMAC { key, message in
        Data(HMAC<SHA384>.authenticationCode(for: message, using: SymmetricKey(data: key)))
    }

    /// HMAC-SHA512 from CryptoKit.
    public static let sha512 = WebhookHMAC { key, message in
        Data(HMAC<SHA512>.authenticationCode(for: message, using: SymmetricKey(data: key)))
    }
    #endif
}
