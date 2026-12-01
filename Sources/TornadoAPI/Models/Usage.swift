import Foundation

/// Response of `GET /usage`. GB values are decimal (1 GB = 1,000,000,000 bytes).
///
/// Field presence follows the account configuration: billing fields appear when a
/// subscription is configured and the lookup succeeds, limit fields when the
/// corresponding key limit is configured.
public struct Usage: Decodable, Sendable, Hashable {
    public let clientName: String
    /// Total number of jobs created.
    public let usageCount: Int
    /// Cumulative transferred volume, not the current size of your bucket.
    public let storageUsageGB: Double
    /// Volume reserved by in-progress jobs.
    public let storageReservedGB: Double?
    /// `storageUsageGB + storageReservedGB`, used for quota enforcement.
    public let storageEffectiveUsageGB: Double?
    /// Start of the billing period, Unix seconds.
    public let billingPeriodStart: Int64?
    /// End of the billing period, Unix seconds.
    public let billingPeriodEnd: Int64?
    /// Whole GB recorded for the first usage summary of the period (a billing counter).
    public let currentPeriodUsageGB: Int?
    public let storageLimitGB: Double?
    public let storageLimitBytes: Int64?
    public let storageRemainingGB: Double?
    /// Set when the billing lookup failed.
    public let billingError: String?
    /// Maximum resolution allowed for the key, for example `"1080"`.
    public let maxResolutionLimit: String?
    public let maxDurationLimitSeconds: Int?
    public let maxFilesizeLimitBytes: Int64?
    /// Maximum file size in MiB, despite the historical `_mb` field name.
    public let maxFilesizeLimitMB: Double?
    /// Present on marketplace responses, whose counters are placeholders.
    public let note: String?

    enum CodingKeys: String, CodingKey {
        case note
        case clientName = "client_name"
        case usageCount = "usage_count"
        case storageUsageGB = "storage_usage_gb"
        case storageReservedGB = "storage_reserved_gb"
        case storageEffectiveUsageGB = "storage_effective_usage_gb"
        case billingPeriodStart = "billing_period_start"
        case billingPeriodEnd = "billing_period_end"
        case currentPeriodUsageGB = "current_period_usage_gb"
        case storageLimitGB = "storage_limit_gb"
        case storageLimitBytes = "storage_limit_bytes"
        case storageRemainingGB = "storage_remaining_gb"
        case billingError = "billing_error"
        case maxResolutionLimit = "max_resolution_limit"
        case maxDurationLimitSeconds = "max_duration_limit_seconds"
        case maxFilesizeLimitBytes = "max_filesize_limit_bytes"
        case maxFilesizeLimitMB = "max_filesize_limit_mb"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        clientName = try c.decode(String.self, forKey: .clientName)
        usageCount = try c.decode(Int.self, forKey: .usageCount)
        storageUsageGB = try c.decode(Double.self, forKey: .storageUsageGB)
        storageReservedGB = c.lenient(Double.self, forKey: .storageReservedGB)
        storageEffectiveUsageGB = c.lenient(Double.self, forKey: .storageEffectiveUsageGB)
        billingPeriodStart = c.lenient(Int64.self, forKey: .billingPeriodStart)
        billingPeriodEnd = c.lenient(Int64.self, forKey: .billingPeriodEnd)
        currentPeriodUsageGB = c.lenient(Int.self, forKey: .currentPeriodUsageGB)
        storageLimitGB = c.lenient(Double.self, forKey: .storageLimitGB)
        storageLimitBytes = c.lenient(Int64.self, forKey: .storageLimitBytes)
        storageRemainingGB = c.lenient(Double.self, forKey: .storageRemainingGB)
        billingError = c.lenient(String.self, forKey: .billingError)
        maxResolutionLimit = c.lenient(String.self, forKey: .maxResolutionLimit)
        maxDurationLimitSeconds = c.lenient(Int.self, forKey: .maxDurationLimitSeconds)
        maxFilesizeLimitBytes = c.lenient(Int64.self, forKey: .maxFilesizeLimitBytes)
        maxFilesizeLimitMB = c.lenient(Double.self, forKey: .maxFilesizeLimitMB)
        note = c.lenient(String.self, forKey: .note)
    }
}
