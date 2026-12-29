import Foundation

/// Status of a job.
///
/// `Pending` and `Processing` are transient; every other documented status is final.
/// A status this SDK version does not know is kept in ``unknown(_:)`` and treated as transient.
public enum JobStatus: Hashable, Sendable, CustomStringConvertible {
    /// Queued, waiting for a worker.
    case pending
    /// Being downloaded, processed or uploaded.
    case processing
    /// The file was delivered.
    case completed
    /// Processing failed or the worker refused the key at pickup.
    case failed
    /// The source refused the content, or the job hit a worker-side limit.
    case warning
    /// Deliberately not processed (DRM-protected audio-only episode, or expired in the queue).
    case skipped
    /// Cancelled by you with `DELETE /jobs/{id}`.
    case cancelled
    /// Cancelled by a Tornado operator.
    case cancelledByAdmin
    /// A status not documented when this SDK version was released.
    case unknown(String)

    /// Creates a status from its API value, for example `"Completed"`.
    public init(rawValue: String) {
        switch rawValue {
        case "Pending": self = .pending
        case "Processing": self = .processing
        case "Completed": self = .completed
        case "Failed": self = .failed
        case "Warning": self = .warning
        case "Skipped": self = .skipped
        case "Cancelled": self = .cancelled
        case "CancelledByAdmin": self = .cancelledByAdmin
        default: self = .unknown(rawValue)
        }
    }

    /// The API value, for example `"Completed"`.
    public var rawValue: String {
        switch self {
        case .pending: return "Pending"
        case .processing: return "Processing"
        case .completed: return "Completed"
        case .failed: return "Failed"
        case .warning: return "Warning"
        case .skipped: return "Skipped"
        case .cancelled: return "Cancelled"
        case .cancelledByAdmin: return "CancelledByAdmin"
        case .unknown(let value): return value
        }
    }

    /// `true` for the final statuses: `Completed`, `Failed`, `Warning`, `Skipped`,
    /// `Cancelled` and `CancelledByAdmin`.
    public var isFinal: Bool {
        switch self {
        case .pending, .processing, .unknown: return false
        case .completed, .failed, .warning, .skipped, .cancelled, .cancelledByAdmin: return true
        }
    }

    /// The value accepted by the `status` filter of `GET /jobs`.
    var listFilterValue: String {
        switch self {
        case .pending: return "pending"
        case .processing: return "processing"
        case .completed: return "completed"
        case .failed: return "failed"
        case .warning: return "warning"
        case .skipped: return "skipped"
        case .cancelled: return "cancelled"
        case .cancelledByAdmin: return "cancelled_by_admin"
        case .unknown(let value): return value
        }
    }

    public var description: String { rawValue }
}

extension JobStatus: Codable {
    public init(from decoder: Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}

/// Details of a typed failure verdict (`failure`), present when `failure_kind` is set.
public struct JobFailure: Decodable, Sendable, Hashable {
    /// Same value as the job's `failure_kind`.
    public let kind: FailureKind
    /// Same text as the job's `error`.
    public let message: String?
    /// Where the verdict was established.
    public let detectedBy: FailureDetector?
    /// `geo_blocked` only: ISO country codes where the video is available.
    public let allowedCountries: [String]?
    /// `geo_blocked` only: ISO country codes where the video is blocked.
    public let blockedCountries: [String]?
    /// `live_upcoming` only: scheduled start time, Unix seconds UTC.
    public let scheduledStartUnix: Int64?

    enum CodingKeys: String, CodingKey {
        case kind, message
        case detectedBy = "detected_by"
        case allowedCountries = "allowed_countries"
        case blockedCountries = "blocked_countries"
        case scheduledStartUnix = "scheduled_start_unix"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = try c.decode(FailureKind.self, forKey: .kind)
        message = c.lenient(String.self, forKey: .message)
        detectedBy = c.lenient(FailureDetector.self, forKey: .detectedBy)
        allowedCountries = c.lenient([String].self, forKey: .allowedCountries)
        blockedCountries = c.lenient([String].self, forKey: .blockedCountries)
        scheduledStartUnix = c.lenient(Int64.self, forKey: .scheduledStartUnix)
    }

    /// `scheduledStartUnix` as a date.
    public var scheduledStart: Date? {
        scheduledStartUnix.map { Date(timeIntervalSince1970: TimeInterval($0)) }
    }
}

/// One output of a job submitted with `clips`.
public struct ClipFile: Decodable, Sendable, Hashable {
    public let clipStart: String?
    public let clipEnd: String?
    public let s3Key: String?
    /// Signed download URL of this excerpt. Use it unchanged, including its query string.
    public let s3URL: String?
    public let fileSize: Int64?

    enum CodingKeys: String, CodingKey {
        case clipStart = "clip_start"
        case clipEnd = "clip_end"
        case s3Key = "s3_key"
        case s3URL = "s3_url"
        case fileSize = "file_size"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        clipStart = c.lenient(String.self, forKey: .clipStart)
        clipEnd = c.lenient(String.self, forKey: .clipEnd)
        s3Key = c.lenient(String.self, forKey: .s3Key)
        s3URL = c.lenient(String.self, forKey: .s3URL)
        fileSize = c.lenient(Int64.self, forKey: .fileSize)
    }
}

/// Why the file of a `Completed` job does not start at the beginning of the video (`content_notice`).
///
/// The job is not a failure: the rest of the video is delivered.
public struct ContentNotice: Decodable, Sendable, Hashable {
    /// `beginning_unavailable`: the first part of a live replay could not be retrieved.
    public let code: String
    /// English sentence for humans. Read the other fields instead of parsing it.
    public let message: String?
    /// Estimated position in the video, in seconds, at which the file starts.
    public let estimatedStartSeconds: Double?
    /// Sequence number of the first segment served by the source; 0 is the beginning of the video.
    public let firstServedSegment: Int?
    /// Measured duration of the file, in seconds. Present only when the source serves just the end of a live replay.
    public let deliveredSeconds: Double?
    /// Duration of the video announced by the source, in seconds. Present with ``deliveredSeconds`` only.
    public let sourceDurationSeconds: Int?

    enum CodingKeys: String, CodingKey {
        case code, message
        case estimatedStartSeconds = "estimated_start_seconds"
        case firstServedSegment = "first_served_segment"
        case deliveredSeconds = "delivered_seconds"
        case sourceDurationSeconds = "source_duration_seconds"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        code = try c.decode(String.self, forKey: .code)
        message = c.lenient(String.self, forKey: .message)
        estimatedStartSeconds = c.lenient(Double.self, forKey: .estimatedStartSeconds)
        firstServedSegment = c.lenient(Int.self, forKey: .firstServedSegment)
        deliveredSeconds = c.lenient(Double.self, forKey: .deliveredSeconds)
        sourceDurationSeconds = c.lenient(Int.self, forKey: .sourceDurationSeconds)
    }
}

/// Timing and processing statistics of a job. Present only once the job is persisted
/// (completed or failed); every field is optional.
public struct JobMetrics: Decodable, Sendable, Hashable {
    /// Download speed in MB/s.
    public let downloadSpeedMbps: Double?
    /// Upload speed in MB/s.
    public let uploadSpeedMbps: Double?
    public let extractDurationMs: Int?
    public let downloadDurationMs: Int?
    public let muxDurationMs: Int?
    public let uploadDurationMs: Int?
    public let totalDurationMs: Int?
    public let precheckDurationMs: Int?
    public let ioWaitMs: Int?
    public let cpuWaitMs: Int?
    public let uploadWaitMs: Int?
    public let subtitleDurationMs: Int?
    public let fileMoveMs: Int?
    public let queueWaitMs: Int?
    public let downloadStrategy: String?
    public let cascadeTotalAttempts: Int?
    public let downloadRetries: Int?
    public let uploadRetries: Int?

    enum CodingKeys: String, CodingKey {
        case downloadSpeedMbps = "download_speed_mbps"
        case uploadSpeedMbps = "upload_speed_mbps"
        case extractDurationMs = "extract_duration_ms"
        case downloadDurationMs = "download_duration_ms"
        case muxDurationMs = "mux_duration_ms"
        case uploadDurationMs = "upload_duration_ms"
        case totalDurationMs = "total_duration_ms"
        case precheckDurationMs = "precheck_duration_ms"
        case ioWaitMs = "io_wait_ms"
        case cpuWaitMs = "cpu_wait_ms"
        case uploadWaitMs = "upload_wait_ms"
        case subtitleDurationMs = "subtitle_duration_ms"
        case fileMoveMs = "file_move_ms"
        case queueWaitMs = "queue_wait_ms"
        case downloadStrategy = "download_strategy"
        case cascadeTotalAttempts = "cascade_total_attempts"
        case downloadRetries = "download_retries"
        case uploadRetries = "upload_retries"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        downloadSpeedMbps = c.lenient(Double.self, forKey: .downloadSpeedMbps)
        uploadSpeedMbps = c.lenient(Double.self, forKey: .uploadSpeedMbps)
        extractDurationMs = c.lenient(Int.self, forKey: .extractDurationMs)
        downloadDurationMs = c.lenient(Int.self, forKey: .downloadDurationMs)
        muxDurationMs = c.lenient(Int.self, forKey: .muxDurationMs)
        uploadDurationMs = c.lenient(Int.self, forKey: .uploadDurationMs)
        totalDurationMs = c.lenient(Int.self, forKey: .totalDurationMs)
        precheckDurationMs = c.lenient(Int.self, forKey: .precheckDurationMs)
        ioWaitMs = c.lenient(Int.self, forKey: .ioWaitMs)
        cpuWaitMs = c.lenient(Int.self, forKey: .cpuWaitMs)
        uploadWaitMs = c.lenient(Int.self, forKey: .uploadWaitMs)
        subtitleDurationMs = c.lenient(Int.self, forKey: .subtitleDurationMs)
        fileMoveMs = c.lenient(Int.self, forKey: .fileMoveMs)
        queueWaitMs = c.lenient(Int.self, forKey: .queueWaitMs)
        downloadStrategy = c.lenient(String.self, forKey: .downloadStrategy)
        cascadeTotalAttempts = c.lenient(Int.self, forKey: .cascadeTotalAttempts)
        downloadRetries = c.lenient(Int.self, forKey: .downloadRetries)
        uploadRetries = c.lenient(Int.self, forKey: .uploadRetries)
    }
}

/// Request parameters echoed back by a completed job. Fields with no value are `nil`.
public struct JobOptions: Decodable, Sendable, Hashable {
    public let format: OutputFormat?
    public let videoCodec: VideoCodec?
    public let audioCodec: AudioCodec?
    public let audioBitrate: String?
    public let videoQuality: Int?
    public let filename: String?
    public let audioOnly: Bool?
    public let downloadSubtitles: Bool?
    public let downloadThumbnail: Bool?
    public let qualityPreset: QualityPreset?
    public let maxResolution: VideoResolution?
    public let clipStart: String?
    public let clipEnd: String?
    public let liveRecording: Bool?
    public let liveFromStart: Bool?
    public let maxDuration: Int?
    public let waitForVideo: Bool?
    public let enableProgressWebhook: Bool?

    enum CodingKeys: String, CodingKey {
        case format
        case videoCodec = "video_codec"
        case audioCodec = "audio_codec"
        case audioBitrate = "audio_bitrate"
        case videoQuality = "video_quality"
        case filename
        case audioOnly = "audio_only"
        case downloadSubtitles = "download_subtitles"
        case downloadThumbnail = "download_thumbnail"
        case qualityPreset = "quality_preset"
        case maxResolution = "max_resolution"
        case clipStart = "clip_start"
        case clipEnd = "clip_end"
        case liveRecording = "live_recording"
        case liveFromStart = "live_from_start"
        case maxDuration = "max_duration"
        case waitForVideo = "wait_for_video"
        case enableProgressWebhook = "enable_progress_webhook"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = c.lenient(OutputFormat.self, forKey: .format)
        videoCodec = c.lenient(VideoCodec.self, forKey: .videoCodec)
        audioCodec = c.lenient(AudioCodec.self, forKey: .audioCodec)
        audioBitrate = c.lenient(String.self, forKey: .audioBitrate)
        videoQuality = c.lenient(Int.self, forKey: .videoQuality)
        filename = c.lenient(String.self, forKey: .filename)
        audioOnly = c.lenient(Bool.self, forKey: .audioOnly)
        downloadSubtitles = c.lenient(Bool.self, forKey: .downloadSubtitles)
        downloadThumbnail = c.lenient(Bool.self, forKey: .downloadThumbnail)
        qualityPreset = c.lenient(QualityPreset.self, forKey: .qualityPreset)
        maxResolution = c.lenient(VideoResolution.self, forKey: .maxResolution)
        clipStart = c.lenient(String.self, forKey: .clipStart)
        clipEnd = c.lenient(String.self, forKey: .clipEnd)
        liveRecording = c.lenient(Bool.self, forKey: .liveRecording)
        liveFromStart = c.lenient(Bool.self, forKey: .liveFromStart)
        maxDuration = c.lenient(Int.self, forKey: .maxDuration)
        waitForVideo = c.lenient(Bool.self, forKey: .waitForVideo)
        enableProgressWebhook = c.lenient(Bool.self, forKey: .enableProgressWebhook)
    }
}

/// A download job, as returned by `GET /jobs/{id}` and `GET /jobs`.
///
/// Active jobs carry only the base fields (`id`, `url`, `status`, `step`, the URLs,
/// `error`, `errorType`, `createdAt`); the other fields appear once the job is persisted.
public struct Job: Decodable, Sendable, Hashable {
    /// Job UUID.
    public let id: String
    /// Original source URL.
    public let url: String
    /// Current status. Use it, not ``step``, to decide what to do with a job.
    public let status: JobStatus
    /// Progress label for display. New labels can be added at any time.
    public let step: String?
    /// Signed download URL, when `Completed`. Use it unchanged, including its query string.
    public let s3URL: String?
    /// Storage object key (returned by `GET /jobs`).
    public let s3Key: String?
    /// Signed URL of the subtitles, when requested and available.
    public let subtitleURL: String?
    /// Signed URL of the thumbnail, when `download_thumbnail` was enabled.
    public let thumbnailURL: String?
    /// Error message, when `Failed`, `Warning` or `Skipped`. The text can change: branch on ``failureKind``.
    public let error: String?
    /// Error classification, present when the job has an ``error``.
    public let errorType: JobErrorType?
    /// Stable class of the outcome, set only when the cause was established with certainty.
    public let failureKind: FailureKind?
    /// Details of the typed verdict, when ``failureKind`` is set.
    public let failure: JobFailure?
    /// Informational notice on a completed job whose requested conversion was not applied.
    public let reencodingNotice: String?
    /// Set on a completed job whose file does not start at the beginning of the video.
    public let contentNotice: ContentNotice?
    /// Title from the source platform.
    public let title: String?
    /// Video or episode description from the source platform (JSON field `description`).
    public let contentDescription: String?
    /// Release or upload date, ISO 8601.
    public let releaseDate: String?
    /// Folder prefix given at creation.
    public let folder: String?
    /// Requested resolution preference, for example `"720"` or `"lowest"`.
    public let requestedQuality: String?
    /// Delivered resolution as its shorter dimension, for example `"1080p"`. `nil` for audio-only jobs.
    public let actualQuality: String?
    /// Batch UUID when the job belongs to a playlist, channel or show batch.
    public let batchID: String?
    /// File size in bytes. For a multi-clip job, the sum of all excerpts.
    public let fileSize: Int64?
    /// Codec of the source video stream, for example `"avc1"`.
    public let nativeVideoCodec: String?
    /// Codec of the source audio stream, for example `"mp4a"`.
    public let nativeAudioCodec: String?
    /// Outputs of a job submitted with `clips`, in request order.
    public let clipFiles: [ClipFile]?
    /// Webhook delivery status, when `webhook_url` was set.
    public let webhookStatus: String?
    /// Webhook delivery attempts, where available.
    public let webhookAttempts: Int?
    /// Last webhook delivery error, where available.
    public let webhookLastError: String?
    /// Creation time, milliseconds since the Unix epoch.
    public let createdAt: Int64?
    /// Completion time, milliseconds since the Unix epoch.
    public let finishedAt: Int64?
    /// Timing and processing statistics.
    public let metrics: JobMetrics
    /// Request parameters echoed back by a completed job.
    public let options: JobOptions

    enum CodingKeys: String, CodingKey {
        case id, url, status, step, error, title, folder
        case s3URL = "s3_url"
        case s3Key = "s3_key"
        case subtitleURL = "subtitle_url"
        case thumbnailURL = "thumbnail_url"
        case errorType = "error_type"
        case failureKind = "failure_kind"
        case failure
        case reencodingNotice = "reencoding_notice"
        case contentNotice = "content_notice"
        case contentDescription = "description"
        case releaseDate = "release_date"
        case requestedQuality = "requested_quality"
        case actualQuality = "actual_quality"
        case batchID = "batch_id"
        case fileSize = "file_size"
        case nativeVideoCodec = "native_video_codec"
        case nativeAudioCodec = "native_audio_codec"
        case clipFiles = "clip_files"
        case webhookStatus = "webhook_status"
        case webhookAttempts = "webhook_attempts"
        case webhookLastError = "webhook_last_error"
        case createdAt = "created_at"
        case finishedAt = "finished_at"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        url = try c.decode(String.self, forKey: .url)
        status = try c.decode(JobStatus.self, forKey: .status)
        step = c.lenient(String.self, forKey: .step)
        s3URL = c.lenient(String.self, forKey: .s3URL)
        s3Key = c.lenient(String.self, forKey: .s3Key)
        subtitleURL = c.lenient(String.self, forKey: .subtitleURL)
        thumbnailURL = c.lenient(String.self, forKey: .thumbnailURL)
        error = c.lenient(String.self, forKey: .error)
        errorType = c.lenient(JobErrorType.self, forKey: .errorType)
        failureKind = c.lenient(FailureKind.self, forKey: .failureKind)
        failure = c.lenient(JobFailure.self, forKey: .failure)
        reencodingNotice = c.lenient(String.self, forKey: .reencodingNotice)
        contentNotice = c.lenient(ContentNotice.self, forKey: .contentNotice)
        title = c.lenient(String.self, forKey: .title)
        contentDescription = c.lenient(String.self, forKey: .contentDescription)
        releaseDate = c.lenient(String.self, forKey: .releaseDate)
        folder = c.lenient(String.self, forKey: .folder)
        requestedQuality = c.lenient(String.self, forKey: .requestedQuality)
        actualQuality = c.lenient(String.self, forKey: .actualQuality)
        batchID = c.lenient(String.self, forKey: .batchID)
        fileSize = c.lenient(Int64.self, forKey: .fileSize)
        nativeVideoCodec = c.lenient(String.self, forKey: .nativeVideoCodec)
        nativeAudioCodec = c.lenient(String.self, forKey: .nativeAudioCodec)
        clipFiles = c.lenient([ClipFile].self, forKey: .clipFiles)
        webhookStatus = c.lenient(String.self, forKey: .webhookStatus)
        webhookAttempts = c.lenient(Int.self, forKey: .webhookAttempts)
        webhookLastError = c.lenient(String.self, forKey: .webhookLastError)
        createdAt = c.lenient(Int64.self, forKey: .createdAt)
        finishedAt = c.lenient(Int64.self, forKey: .finishedAt)
        metrics = try JobMetrics(from: decoder)
        options = try JobOptions(from: decoder)
    }

    /// ``s3URL`` as a `URL`.
    public var downloadURL: URL? { s3URL.flatMap(URL.init(string:)) }

    /// ``createdAt`` as a date.
    public var createdDate: Date? { createdAt.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) } }

    /// ``finishedAt`` as a date.
    public var finishedDate: Date? { finishedAt.map { Date(timeIntervalSince1970: TimeInterval($0) / 1000) } }
}

/// A page of `GET /jobs`, newest first.
public struct JobPage: Decodable, Sendable, Hashable {
    public let jobs: [Job]
    /// Total matching jobs before pagination.
    public let total: Int
    public let limit: Int
    public let offset: Int
}
