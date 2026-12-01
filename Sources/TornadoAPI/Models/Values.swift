import Foundation

/// A string value from a set documented by the API, which also accepts
/// values this SDK version does not know yet.
///
/// Every conforming type can be written as a string literal:
/// `request.format = "mkv"` is the same as `request.format = .mkv`.
public protocol TornadoStringValue: RawRepresentable, Hashable, Sendable, Codable,
    ExpressibleByStringLiteral, CustomStringConvertible where RawValue == String {
    init(rawValue: String)
}

extension TornadoStringValue {
    public init(stringLiteral value: String) { self.init(rawValue: value) }
    public var description: String { rawValue }
}

/// Output container format (`format`).
public struct OutputFormat: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let mp4: OutputFormat = "mp4"
    public static let mkv: OutputFormat = "mkv"
    public static let webm: OutputFormat = "webm"
    public static let mov: OutputFormat = "mov"
    public static let m4a: OutputFormat = "m4a"
    public static let mp3: OutputFormat = "mp3"
    public static let ogg: OutputFormat = "ogg"
    public static let opus: OutputFormat = "opus"
}

/// Video codec (`video_codec`). `copy` keeps the source stream without re-encoding.
public struct VideoCodec: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let copy: VideoCodec = "copy"
    public static let h264: VideoCodec = "h264"
    public static let h265: VideoCodec = "h265"
    public static let hevc: VideoCodec = "hevc"
    public static let vp9: VideoCodec = "vp9"
    public static let vp8: VideoCodec = "vp8"
}

/// Audio codec (`audio_codec`). `copy` keeps the source stream without re-encoding.
public struct AudioCodec: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let copy: AudioCodec = "copy"
    public static let aac: AudioCodec = "aac"
    public static let opus: AudioCodec = "opus"
    public static let mp3: AudioCodec = "mp3"
    public static let vorbis: AudioCodec = "vorbis"
}

/// Quality preset (`quality_preset`), which overrides `video_quality`.
public struct QualityPreset: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let highest: QualityPreset = "highest"
    public static let high: QualityPreset = "high"
    public static let medium: QualityPreset = "medium"
    public static let low: QualityPreset = "low"
    public static let lowest: QualityPreset = "lowest"
}

/// Video resolution preference (`max_resolution`), expressed as the shorter dimension.
public struct VideoResolution: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let best: VideoResolution = "best"
    public static let lowest: VideoResolution = "lowest"
    public static let p2160: VideoResolution = "2160"
    public static let p1440: VideoResolution = "1440"
    public static let p1080: VideoResolution = "1080"
    public static let p720: VideoResolution = "720"
    public static let p480: VideoResolution = "480"
    public static let p360: VideoResolution = "360"
    public static let p240: VideoResolution = "240"
    public static let p144: VideoResolution = "144"
}

/// Provider of a saved storage destination (`storage_provider`).
public struct StorageProvider: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// S3-compatible storage (AWS S3, Cloudflare R2, MinIO…).
    public static let s3: StorageProvider = "s3"
    /// Azure Blob Storage.
    public static let blob: StorageProvider = "blob"
    /// Google Cloud Storage.
    public static let gcs: StorageProvider = "gcs"
    /// Alibaba Cloud OSS.
    public static let oss: StorageProvider = "oss"
}

/// Classification of a job error (`error_type`).
public struct JobErrorType: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// Content, access rule, quota or skip reason. Returned with `Warning` and `Skipped`.
    public static let warning: JobErrorType = "warning"
    /// Processing failure, destination refusal or account refusal. Returned with `Failed`.
    public static let error: JobErrorType = "error"
}

/// Stable, machine-readable class of a job outcome (`failure_kind`).
///
/// Branch on this value rather than on the text of `error`, which can change.
public struct FailureKind: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    // Content verdicts (status `Warning`).
    public static let geoBlocked: FailureKind = "geo_blocked"
    public static let `private`: FailureKind = "private"
    public static let membersOnly: FailureKind = "members_only"
    public static let premiumOnly: FailureKind = "premium_only"
    public static let ageRestricted: FailureKind = "age_restricted"
    public static let deletedByUploader: FailureKind = "deleted_by_uploader"
    public static let copyrightTakedown: FailureKind = "copyright_takedown"
    public static let policyViolation: FailureKind = "policy_violation"
    public static let accountTerminated: FailureKind = "account_terminated"
    public static let liveUpcoming: FailureKind = "live_upcoming"
    public static let signInRequired: FailureKind = "sign_in_required"

    // Storage destination refusals (status `Failed`).
    public static let destinationPermission: FailureKind = "destination_permission"
    public static let destinationNotFound: FailureKind = "destination_not_found"
    public static let destinationCredentials: FailureKind = "destination_credentials"
    public static let destinationBilling: FailureKind = "destination_billing"

    // Account refusals after submission (status `Failed`).
    public static let budgetPaused: FailureKind = "budget_paused"
    public static let keyPaused: FailureKind = "key_paused"
    public static let subscriptionSuspended: FailureKind = "subscription_suspended"
    public static let apiKeyRevoked: FailureKind = "api_key_revoked"
}

/// Where a failure verdict was established (`failure.detected_by`).
public struct FailureDetector: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// Established before any download started.
    public static let precheck: FailureDetector = "precheck"
    /// Established while extracting the video.
    public static let native: FailureDetector = "native"
    /// Reported by your storage destination.
    public static let destination: FailureDetector = "destination"
    /// The queued job's key was refused at pickup.
    public static let worker: FailureDetector = "worker"
}

/// Status of a playlist, channel or Spotify show batch.
public struct BatchStatus: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// Created with `paused: true`, waiting for ``TornadoClient/startBatch(id:)``.
    public static let paused: BatchStatus = "paused"
    /// In progress.
    public static let processing: BatchStatus = "processing"
    /// Every child finished successfully.
    public static let completed: BatchStatus = "completed"
    /// Every child is done, but some failed or were skipped.
    public static let finished: BatchStatus = "finished"
}

/// Classification returned by `POST /is-short`.
public struct VideoType: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let short: VideoType = "short"
    public static let video: VideoType = "video"
    public static let live: VideoType = "live"
}

/// Outcome of `DELETE /jobs/{id}`.
public struct CancellationStatus: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// The job was still queued and is gone.
    public static let cancelled: CancellationStatus = "cancelled"
    /// The job was in flight; the worker aborts at its next checkpoint.
    public static let cancelling: CancellationStatus = "cancelling"
}

/// Stage reported by a progress webhook.
public struct ProgressStage: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    public static let downloading: ProgressStage = "downloading"
    public static let downloadComplete: ProgressStage = "download_complete"
    public static let muxing: ProgressStage = "muxing"
    public static let muxComplete: ProgressStage = "mux_complete"
    public static let uploading: ProgressStage = "uploading"
}
