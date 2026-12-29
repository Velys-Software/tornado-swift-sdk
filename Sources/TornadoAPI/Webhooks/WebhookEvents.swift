import Foundation

/// A notification sent to the `webhook_url` of a job or batch.
///
/// Deduplicate by event type and job ID (or batch ID): deliveries can be repeated.
public enum WebhookEvent: Decodable, Sendable, Hashable {
    /// `job_processing`: a worker picked up the job.
    case jobProcessing(JobProcessingEvent)
    /// `job_completed`: the file was delivered.
    case jobCompleted(JobCompletedEvent)
    /// `job_failed`: technical failure (job status `Failed`).
    case jobFailed(JobFailureEvent)
    /// `job_warning`: content warning (job status `Warning`).
    case jobWarning(JobFailureEvent)
    /// `job_skipped`: the job was skipped (job status `Skipped`).
    case jobSkipped(JobSkippedEvent)
    /// `progress`: processing stage update, sent when `enable_progress_webhook` is set.
    case progress(JobProgressEvent)
    /// `batch_completed`: every child of a batch is done.
    case batchCompleted(BatchCompletedEvent)
    /// An event type not documented when this SDK version was released.
    case unknown(type: String, payload: JSONValue)

    private enum TypeKey: String, CodingKey { case type }

    public init(from decoder: Decoder) throws {
        let type = try decoder.container(keyedBy: TypeKey.self).decode(String.self, forKey: .type)
        switch type {
        case "job_processing": self = .jobProcessing(try JobProcessingEvent(from: decoder))
        case "job_completed": self = .jobCompleted(try JobCompletedEvent(from: decoder))
        case "job_failed": self = .jobFailed(try JobFailureEvent(from: decoder))
        case "job_warning": self = .jobWarning(try JobFailureEvent(from: decoder))
        case "job_skipped": self = .jobSkipped(try JobSkippedEvent(from: decoder))
        case "progress": self = .progress(try JobProgressEvent(from: decoder))
        case "batch_completed": self = .batchCompleted(try BatchCompletedEvent(from: decoder))
        default: self = .unknown(type: type, payload: try JSONValue(from: decoder))
        }
    }
}

/// Payload of `job_processing`.
public struct JobProcessingEvent: Decodable, Sendable, Hashable {
    public let jobID: String
    public let url: String
    public let status: String?
    public let message: String?

    enum CodingKeys: String, CodingKey {
        case url, status, message
        case jobID = "job_id"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        jobID = try c.decode(String.self, forKey: .jobID)
        url = try c.decode(String.self, forKey: .url)
        status = c.lenient(String.self, forKey: .status)
        message = c.lenient(String.self, forKey: .message)
    }
}

/// Payload of `job_completed`.
public struct JobCompletedEvent: Decodable, Sendable, Hashable {
    public let jobID: String
    public let url: String
    public let status: String?
    /// Storage key of the file. Not downloadable on its own: use ``s3URL``.
    public let key: String?
    /// Delivery URL; can be `nil` depending on the destination.
    public let s3URL: String?
    public let folder: String?
    public let title: String?
    /// Content description (JSON field `description`).
    public let contentDescription: String?
    public let releaseDate: String?
    /// Name of the source channel.
    public let channel: String?
    public let subtitleKey: String?
    public let subtitleURL: String?
    public let thumbnailKey: String?
    public let thumbnailURL: String?
    /// Outputs of a multi-clip job, in request order.
    public let clipFiles: [ClipFile]?
    /// Set when the file does not start at the beginning of the video.
    public let contentNotice: ContentNotice?
    /// Set when the requested conversion was not applied.
    public let reencodingNotice: String?

    enum CodingKeys: String, CodingKey {
        case url, status, key, folder, title, channel
        case jobID = "job_id"
        case s3URL = "s3_url"
        case contentDescription = "description"
        case releaseDate = "release_date"
        case subtitleKey = "subtitle_key"
        case subtitleURL = "subtitle_url"
        case thumbnailKey = "thumbnail_key"
        case thumbnailURL = "thumbnail_url"
        case clipFiles = "clip_files"
        case contentNotice = "content_notice"
        case reencodingNotice = "reencoding_notice"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        jobID = try c.decode(String.self, forKey: .jobID)
        url = try c.decode(String.self, forKey: .url)
        status = c.lenient(String.self, forKey: .status)
        key = c.lenient(String.self, forKey: .key)
        s3URL = c.lenient(String.self, forKey: .s3URL)
        folder = c.lenient(String.self, forKey: .folder)
        title = c.lenient(String.self, forKey: .title)
        contentDescription = c.lenient(String.self, forKey: .contentDescription)
        releaseDate = c.lenient(String.self, forKey: .releaseDate)
        channel = c.lenient(String.self, forKey: .channel)
        subtitleKey = c.lenient(String.self, forKey: .subtitleKey)
        subtitleURL = c.lenient(String.self, forKey: .subtitleURL)
        thumbnailKey = c.lenient(String.self, forKey: .thumbnailKey)
        thumbnailURL = c.lenient(String.self, forKey: .thumbnailURL)
        clipFiles = c.lenient([ClipFile].self, forKey: .clipFiles)
        contentNotice = c.lenient(ContentNotice.self, forKey: .contentNotice)
        reencodingNotice = c.lenient(String.self, forKey: .reencodingNotice)
    }
}

/// Payload of `job_failed` and `job_warning`.
public struct JobFailureEvent: Decodable, Sendable, Hashable {
    public let jobID: String
    public let url: String
    public let status: String?
    /// Same text as the job's `error`.
    public let error: String?
    /// `nil` when no typed verdict exists.
    public let failureKind: FailureKind?
    public let failure: JobFailure?

    enum CodingKeys: String, CodingKey {
        case url, status, error, failure
        case jobID = "job_id"
        case failureKind = "failure_kind"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        jobID = try c.decode(String.self, forKey: .jobID)
        url = try c.decode(String.self, forKey: .url)
        status = c.lenient(String.self, forKey: .status)
        error = c.lenient(String.self, forKey: .error)
        failureKind = c.lenient(FailureKind.self, forKey: .failureKind)
        failure = c.lenient(JobFailure.self, forKey: .failure)
    }
}

/// Payload of `job_skipped`.
public struct JobSkippedEvent: Decodable, Sendable, Hashable {
    public let jobID: String
    public let url: String
    public let status: String?
    /// Why the job was skipped.
    public let reason: String?

    enum CodingKeys: String, CodingKey {
        case url, status, reason
        case jobID = "job_id"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        jobID = try c.decode(String.self, forKey: .jobID)
        url = try c.decode(String.self, forKey: .url)
        status = c.lenient(String.self, forKey: .status)
        reason = c.lenient(String.self, forKey: .reason)
    }
}

/// Payload of `progress`. These notifications have no retry or signing guarantee.
public struct JobProgressEvent: Decodable, Sendable, Hashable {
    public let jobID: String
    public let url: String?
    public let stage: ProgressStage
    public let progressPercent: Int?

    enum CodingKeys: String, CodingKey {
        case url, stage
        case jobID = "job_id"
        case progressPercent = "progress_percent"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        jobID = try c.decode(String.self, forKey: .jobID)
        stage = try c.decode(ProgressStage.self, forKey: .stage)
        url = c.lenient(String.self, forKey: .url)
        progressPercent = c.lenient(Int.self, forKey: .progressPercent)
    }
}

/// Payload of `batch_completed`.
public struct BatchCompletedEvent: Decodable, Sendable, Hashable {
    public let batchID: String
    /// `completed` (all succeeded) or `finished` (some failed or were skipped).
    public let status: BatchStatus
    public let showURL: String?
    public let folder: String?
    public let totalEpisodes: Int?
    public let completedEpisodes: Int?
    /// Failed children, including content warnings.
    public let failedEpisodes: Int?
    public let skippedEpisodes: Int?

    enum CodingKeys: String, CodingKey {
        case status, folder
        case batchID = "batch_id"
        case showURL = "show_url"
        case totalEpisodes = "total_episodes"
        case completedEpisodes = "completed_episodes"
        case failedEpisodes = "failed_episodes"
        case skippedEpisodes = "skipped_episodes"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        batchID = try c.decode(String.self, forKey: .batchID)
        status = try c.decode(BatchStatus.self, forKey: .status)
        showURL = c.lenient(String.self, forKey: .showURL)
        folder = c.lenient(String.self, forKey: .folder)
        totalEpisodes = c.lenient(Int.self, forKey: .totalEpisodes)
        completedEpisodes = c.lenient(Int.self, forKey: .completedEpisodes)
        failedEpisodes = c.lenient(Int.self, forKey: .failedEpisodes)
        skippedEpisodes = c.lenient(Int.self, forKey: .skippedEpisodes)
    }
}

/// Name of an organization endpoint event.
public struct OrganizationEventName: TornadoStringValue {
    public let rawValue: String
    public init(rawValue: String) { self.rawValue = rawValue }

    /// A job completed.
    public static let jobCompleted: OrganizationEventName = "job.completed"
    /// A job failed or ended with a warning.
    public static let jobFailed: OrganizationEventName = "job.failed"
}

/// An event delivered to an organization endpoint configured in the dashboard.
///
/// Deduplicate on ``deliveryID`` before acting on it.
public struct OrganizationWebhookEvent: Decodable, Sendable, Hashable {
    public let event: OrganizationEventName
    /// Unique ID of this delivery.
    public let deliveryID: String
    /// Event time, as sent by the API.
    public let at: String?
    /// Job fields.
    public let data: [String: JSONValue]

    enum CodingKeys: String, CodingKey {
        case event, at, data
        case deliveryID = "delivery_id"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        event = try c.decode(OrganizationEventName.self, forKey: .event)
        deliveryID = try c.decode(String.self, forKey: .deliveryID)
        at = c.lenient(String.self, forKey: .at)
        data = c.lenient([String: JSONValue].self, forKey: .data) ?? [:]
    }

    /// `data.job_id`.
    public var jobID: String? { data["job_id"]?.stringValue }
}
