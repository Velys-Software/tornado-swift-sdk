import Foundation

/// Body of `POST /jobs`. Only ``url`` is required; `nil` fields are omitted and take
/// the server default.
///
/// - Important: a URL containing a genuine YouTube playlist ID (`list=PL…`, `UU…`, `OL…`),
///   a YouTube channel URL or a Spotify show URL creates a whole batch, not one job.
///   The result is then ``CreateJobResult/batch(_:)``.
public struct CreateJobRequest: Encodable, Sendable, Hashable {
    /// Video, playlist, channel or show URL.
    public var url: String
    /// Output container. Default: `mp4`, or `m4a` when ``audioOnly`` is `true`.
    public var format: OutputFormat?
    /// Video codec. Default: `copy`.
    public var videoCodec: VideoCodec?
    /// Audio codec. Default: `copy`, with automatic fallback to `aac` if incompatible.
    public var audioCodec: AudioCodec?
    /// Audio bitrate when transcoding: `64k`, `128k`, `192k`, `256k` or `320k`.
    public var audioBitrate: String?
    /// Video quality CRF, 0–51 (lower is better). Used only when ``videoCodec`` is not `copy`.
    public var videoQuality: Int?
    /// Custom filename without extension, at most 255 characters.
    public var filename: String?
    /// Folder prefix in your storage, at most 200 characters.
    public var folder: String?
    /// URL that receives the job's webhook notifications.
    public var webhookURL: String?
    /// Extract the audio track only.
    public var audioOnly: Bool?
    /// Download subtitles if available.
    public var downloadSubtitles: Bool?
    /// Download the thumbnail. The documentation warns not to rely on it for YouTube.
    public var downloadThumbnail: Bool?
    /// Quality preset that overrides ``videoQuality``.
    public var qualityPreset: QualityPreset?
    /// Resolution preference, by shorter dimension.
    public var maxResolution: VideoResolution?
    /// Clip start: `HH:MM:SS`, `MM:SS` or seconds.
    public var clipStart: String?
    /// Clip end: `HH:MM:SS`, `MM:SS` or seconds. Must be greater than ``clipStart``.
    public var clipEnd: String?
    /// 1–100 ranges delivered as separate files from one source download.
    /// Mutually exclusive with ``clipStart``/``clipEnd``.
    public var clips: [ClipRange]?
    /// Live stream recording mode. Auto-detected for live URLs.
    public var liveRecording: Bool?
    /// For live streams, record from the beginning instead of the live point.
    public var liveFromStart: Bool?
    /// Maximum recording duration in seconds.
    public var maxDuration: Int?
    /// Wait for a scheduled or upcoming stream to start.
    public var waitForVideo: Bool?
    /// Send progress webhooks during processing.
    public var enableProgressWebhook: Bool?
    /// Inline storage credentials for this job. Mutually exclusive with ``storageProvider``.
    public var storage: InlineStorage?
    /// Deliver to one of your saved destinations. Mutually exclusive with ``storage``.
    public var storageProvider: StorageProvider?
    /// Spotify show batches only: create the batch paused.
    public var paused: Bool?
    /// Netscape `cookies.txt` export of an age-verified YouTube account, for one
    /// age-restricted YouTube video only. Never printed by this SDK.
    public var cookies: String?

    public init(
        url: String,
        format: OutputFormat? = nil,
        videoCodec: VideoCodec? = nil,
        audioCodec: AudioCodec? = nil,
        audioBitrate: String? = nil,
        videoQuality: Int? = nil,
        filename: String? = nil,
        folder: String? = nil,
        webhookURL: String? = nil,
        audioOnly: Bool? = nil,
        downloadSubtitles: Bool? = nil,
        downloadThumbnail: Bool? = nil,
        qualityPreset: QualityPreset? = nil,
        maxResolution: VideoResolution? = nil,
        clipStart: String? = nil,
        clipEnd: String? = nil,
        clips: [ClipRange]? = nil,
        liveRecording: Bool? = nil,
        liveFromStart: Bool? = nil,
        maxDuration: Int? = nil,
        waitForVideo: Bool? = nil,
        enableProgressWebhook: Bool? = nil,
        storage: InlineStorage? = nil,
        storageProvider: StorageProvider? = nil,
        paused: Bool? = nil,
        cookies: String? = nil
    ) {
        self.url = url
        self.format = format
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
        self.audioBitrate = audioBitrate
        self.videoQuality = videoQuality
        self.filename = filename
        self.folder = folder
        self.webhookURL = webhookURL
        self.audioOnly = audioOnly
        self.downloadSubtitles = downloadSubtitles
        self.downloadThumbnail = downloadThumbnail
        self.qualityPreset = qualityPreset
        self.maxResolution = maxResolution
        self.clipStart = clipStart
        self.clipEnd = clipEnd
        self.clips = clips
        self.liveRecording = liveRecording
        self.liveFromStart = liveFromStart
        self.maxDuration = maxDuration
        self.waitForVideo = waitForVideo
        self.enableProgressWebhook = enableProgressWebhook
        self.storage = storage
        self.storageProvider = storageProvider
        self.paused = paused
        self.cookies = cookies
    }

    enum CodingKeys: String, CodingKey {
        case url, format, filename, folder, clips, storage, paused, cookies
        case videoCodec = "video_codec"
        case audioCodec = "audio_codec"
        case audioBitrate = "audio_bitrate"
        case videoQuality = "video_quality"
        case webhookURL = "webhook_url"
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
        case storageProvider = "storage_provider"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(url, forKey: .url)
        try c.encodeIfPresent(format, forKey: .format)
        try c.encodeIfPresent(videoCodec, forKey: .videoCodec)
        try c.encodeIfPresent(audioCodec, forKey: .audioCodec)
        try c.encodeIfPresent(audioBitrate, forKey: .audioBitrate)
        try c.encodeIfPresent(videoQuality, forKey: .videoQuality)
        try c.encodeIfPresent(filename, forKey: .filename)
        try c.encodeIfPresent(folder, forKey: .folder)
        try c.encodeIfPresent(webhookURL, forKey: .webhookURL)
        try c.encodeIfPresent(audioOnly, forKey: .audioOnly)
        try c.encodeIfPresent(downloadSubtitles, forKey: .downloadSubtitles)
        try c.encodeIfPresent(downloadThumbnail, forKey: .downloadThumbnail)
        try c.encodeIfPresent(qualityPreset, forKey: .qualityPreset)
        try c.encodeIfPresent(maxResolution, forKey: .maxResolution)
        try c.encodeIfPresent(clipStart, forKey: .clipStart)
        try c.encodeIfPresent(clipEnd, forKey: .clipEnd)
        try c.encodeIfPresent(clips, forKey: .clips)
        try c.encodeIfPresent(liveRecording, forKey: .liveRecording)
        try c.encodeIfPresent(liveFromStart, forKey: .liveFromStart)
        try c.encodeIfPresent(maxDuration, forKey: .maxDuration)
        try c.encodeIfPresent(waitForVideo, forKey: .waitForVideo)
        try c.encodeIfPresent(enableProgressWebhook, forKey: .enableProgressWebhook)
        try c.encodeIfPresent(storage, forKey: .storage)
        try c.encodeIfPresent(storageProvider, forKey: .storageProvider)
        try c.encodeIfPresent(paused, forKey: .paused)
        try c.encodeIfPresent(cookies, forKey: .cookies)
    }
}

extension CreateJobRequest: CustomReflectable {
    public var customMirror: Mirror {
        redactedMirror(self, [
            ("url", url), ("format", format), ("videoCodec", videoCodec), ("audioCodec", audioCodec),
            ("audioBitrate", audioBitrate), ("videoQuality", videoQuality), ("filename", filename),
            ("folder", folder), ("webhookURL", webhookURL), ("audioOnly", audioOnly),
            ("downloadSubtitles", downloadSubtitles), ("downloadThumbnail", downloadThumbnail),
            ("qualityPreset", qualityPreset), ("maxResolution", maxResolution), ("clipStart", clipStart),
            ("clipEnd", clipEnd), ("clips", clips), ("liveRecording", liveRecording),
            ("liveFromStart", liveFromStart), ("maxDuration", maxDuration), ("waitForVideo", waitForVideo),
            ("enableProgressWebhook", enableProgressWebhook), ("storage", storage),
            ("storageProvider", storageProvider), ("paused", paused), ("cookies", cookies),
        ], secrets: ["cookies"])
    }
}

/// One excerpt of a multi-clip job (`clips[]`).
public struct ClipRange: Encodable, Sendable, Hashable {
    /// Start: seconds, `MM:SS` or `HH:MM:SS`.
    public var start: String
    /// End: seconds, `MM:SS` or `HH:MM:SS`.
    public var end: String

    public init(start: String, end: String) {
        self.start = start
        self.end = end
    }

    enum CodingKeys: String, CodingKey {
        case start = "clip_start"
        case end = "clip_end"
    }
}

/// Inline storage credentials (`storage`), validated by the API before the job is accepted.
/// Credential fields are never printed by this SDK.
public enum InlineStorage: Encodable, Sendable, Hashable {
    case s3(S3Storage)
    case blob(AzureBlobStorage)
    case gcs(GCSStorage)
    case oss(OSSStorage)

    public func encode(to encoder: Encoder) throws {
        switch self {
        case .s3(let value): try value.encode(to: encoder)
        case .blob(let value): try value.encode(to: encoder)
        case .gcs(let value): try value.encode(to: encoder)
        case .oss(let value): try value.encode(to: encoder)
        }
    }
}

/// S3-compatible storage (`provider: "s3"`): AWS S3, Cloudflare R2, MinIO…
public struct S3Storage: Encodable, Sendable, Hashable, CustomReflectable {
    public var endpoint: String
    public var bucket: String
    /// AWS region, or `auto` for R2.
    public var region: String
    public var accessKey: String
    public var secretKey: String
    public var folderPrefix: String?
    /// Top-level folder. Server default: `videos`.
    public var baseFolder: String?

    public init(endpoint: String, bucket: String, region: String, accessKey: String, secretKey: String,
                folderPrefix: String? = nil, baseFolder: String? = nil) {
        self.endpoint = endpoint
        self.bucket = bucket
        self.region = region
        self.accessKey = accessKey
        self.secretKey = secretKey
        self.folderPrefix = folderPrefix
        self.baseFolder = baseFolder
    }

    enum CodingKeys: String, CodingKey {
        case provider, endpoint, bucket, region
        case accessKey = "access_key"
        case secretKey = "secret_key"
        case folderPrefix = "folder_prefix"
        case baseFolder = "base_folder"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode("s3", forKey: .provider)
        try c.encode(endpoint, forKey: .endpoint)
        try c.encode(bucket, forKey: .bucket)
        try c.encode(region, forKey: .region)
        try c.encode(accessKey, forKey: .accessKey)
        try c.encode(secretKey, forKey: .secretKey)
        try c.encodeIfPresent(folderPrefix, forKey: .folderPrefix)
        try c.encodeIfPresent(baseFolder, forKey: .baseFolder)
    }

    public var customMirror: Mirror {
        redactedMirror(self, [
            ("endpoint", endpoint), ("bucket", bucket), ("region", region), ("accessKey", accessKey),
            ("secretKey", secretKey), ("folderPrefix", folderPrefix), ("baseFolder", baseFolder),
        ], secrets: ["accessKey", "secretKey"])
    }
}

/// Azure Blob Storage (`provider: "blob"`). Provide ``accountKey`` or ``sasToken``;
/// the account key takes precedence when both are present.
public struct AzureBlobStorage: Encodable, Sendable, Hashable, CustomReflectable {
    public var accountName: String
    public var container: String
    public var accountKey: String?
    public var sasToken: String?
    public var folderPrefix: String?
    public var baseFolder: String?

    public init(accountName: String, container: String, accountKey: String? = nil, sasToken: String? = nil,
                folderPrefix: String? = nil, baseFolder: String? = nil) {
        self.accountName = accountName
        self.container = container
        self.accountKey = accountKey
        self.sasToken = sasToken
        self.folderPrefix = folderPrefix
        self.baseFolder = baseFolder
    }

    enum CodingKeys: String, CodingKey {
        case provider, container
        case accountName = "account_name"
        case accountKey = "account_key"
        case sasToken = "sas_token"
        case folderPrefix = "folder_prefix"
        case baseFolder = "base_folder"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode("blob", forKey: .provider)
        try c.encode(accountName, forKey: .accountName)
        try c.encode(container, forKey: .container)
        try c.encodeIfPresent(accountKey, forKey: .accountKey)
        try c.encodeIfPresent(sasToken, forKey: .sasToken)
        try c.encodeIfPresent(folderPrefix, forKey: .folderPrefix)
        try c.encodeIfPresent(baseFolder, forKey: .baseFolder)
    }

    public var customMirror: Mirror {
        redactedMirror(self, [
            ("accountName", accountName), ("container", container), ("accountKey", accountKey),
            ("sasToken", sasToken), ("folderPrefix", folderPrefix), ("baseFolder", baseFolder),
        ], secrets: ["accountKey", "sasToken"])
    }
}

/// Google Cloud Storage (`provider: "gcs"`).
public struct GCSStorage: Encodable, Sendable, Hashable, CustomReflectable {
    public var projectID: String
    public var bucket: String
    /// Full service account JSON, as a string.
    public var serviceAccountJSON: String
    public var folderPrefix: String?
    public var baseFolder: String?

    public init(projectID: String, bucket: String, serviceAccountJSON: String,
                folderPrefix: String? = nil, baseFolder: String? = nil) {
        self.projectID = projectID
        self.bucket = bucket
        self.serviceAccountJSON = serviceAccountJSON
        self.folderPrefix = folderPrefix
        self.baseFolder = baseFolder
    }

    enum CodingKeys: String, CodingKey {
        case provider, bucket
        case projectID = "project_id"
        case serviceAccountJSON = "service_account_json"
        case folderPrefix = "folder_prefix"
        case baseFolder = "base_folder"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode("gcs", forKey: .provider)
        try c.encode(projectID, forKey: .projectID)
        try c.encode(bucket, forKey: .bucket)
        try c.encode(serviceAccountJSON, forKey: .serviceAccountJSON)
        try c.encodeIfPresent(folderPrefix, forKey: .folderPrefix)
        try c.encodeIfPresent(baseFolder, forKey: .baseFolder)
    }

    public var customMirror: Mirror {
        redactedMirror(self, [
            ("projectID", projectID), ("bucket", bucket), ("serviceAccountJSON", serviceAccountJSON),
            ("folderPrefix", folderPrefix), ("baseFolder", baseFolder),
        ], secrets: ["serviceAccountJSON"])
    }
}

/// Alibaba Cloud OSS (`provider: "oss"`).
public struct OSSStorage: Encodable, Sendable, Hashable, CustomReflectable {
    public var endpoint: String
    public var bucket: String
    public var accessKeyID: String
    public var accessKeySecret: String
    public var folderPrefix: String?
    public var baseFolder: String?

    public init(endpoint: String, bucket: String, accessKeyID: String, accessKeySecret: String,
                folderPrefix: String? = nil, baseFolder: String? = nil) {
        self.endpoint = endpoint
        self.bucket = bucket
        self.accessKeyID = accessKeyID
        self.accessKeySecret = accessKeySecret
        self.folderPrefix = folderPrefix
        self.baseFolder = baseFolder
    }

    enum CodingKeys: String, CodingKey {
        case provider, endpoint, bucket
        case accessKeyID = "access_key_id"
        case accessKeySecret = "access_key_secret"
        case folderPrefix = "folder_prefix"
        case baseFolder = "base_folder"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode("oss", forKey: .provider)
        try c.encode(endpoint, forKey: .endpoint)
        try c.encode(bucket, forKey: .bucket)
        try c.encode(accessKeyID, forKey: .accessKeyID)
        try c.encode(accessKeySecret, forKey: .accessKeySecret)
        try c.encodeIfPresent(folderPrefix, forKey: .folderPrefix)
        try c.encodeIfPresent(baseFolder, forKey: .baseFolder)
    }

    public var customMirror: Mirror {
        redactedMirror(self, [
            ("endpoint", endpoint), ("bucket", bucket), ("accessKeyID", accessKeyID),
            ("accessKeySecret", accessKeySecret), ("folderPrefix", folderPrefix), ("baseFolder", baseFolder),
        ], secrets: ["accessKeyID", "accessKeySecret"])
    }
}

/// Response of `POST /jobs`: one job, or a batch for a playlist, channel or Spotify show.
public enum CreateJobResult: Decodable, Sendable, Hashable {
    /// A single job was created.
    case job(id: String)
    /// A batch was created: one job per video or episode.
    case batch(BatchCreation)

    /// The job ID, for a single job.
    public var jobID: String? {
        if case .job(let id) = self { return id }
        return nil
    }

    /// The batch, for a playlist, channel or show URL.
    public var batch: BatchCreation? {
        if case .batch(let batch) = self { return batch }
        return nil
    }

    enum CodingKeys: String, CodingKey {
        case jobID = "job_id"
        case batchID = "batch_id"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let id = try c.decodeIfPresent(String.self, forKey: .jobID) {
            self = .job(id: id)
        } else if c.contains(.batchID) {
            self = .batch(try BatchCreation(from: decoder))
        } else {
            throw DecodingError.dataCorrupted(.init(
                codingPath: c.codingPath,
                debugDescription: "Expected job_id or batch_id in the POST /jobs response"))
        }
    }
}

/// Response of `POST /jobs` with its notice, from ``TornadoClient/createJobWithNotice(_:)``.
public struct JobCreation: Decodable, Sendable, Hashable {
    /// The job or the batch created.
    public let result: CreateJobResult
    /// Informational notice when the requested conversion will not be applied.
    public let reencodingNotice: String?

    enum CodingKeys: String, CodingKey {
        case reencodingNotice = "reencoding_notice"
    }

    public init(from decoder: Decoder) throws {
        result = try CreateJobResult(from: decoder)
        reencodingNotice = try decoder.container(keyedBy: CodingKeys.self).lenient(String.self, forKey: .reencodingNotice)
    }
}

/// A batch created by `POST /jobs` from a playlist, a channel or a Spotify show.
public struct BatchCreation: Decodable, Sendable, Hashable {
    public let batchID: String
    /// Spotify shows: number of episodes.
    public let totalEpisodes: Int?
    /// Spotify shows: whether the batch was created paused.
    public let paused: Bool?
    /// Spotify shows: episode details.
    public let episodes: [BatchEpisode]?
    /// Spotify shows: job ID of each episode (legacy field).
    public let episodeJobs: [String]?
    /// YouTube playlists and channels: number of videos.
    public let totalVideos: Int?
    /// YouTube playlists and channels: job ID of each video.
    public let videoJobs: [String]?
    /// YouTube channels: channel ID.
    public let channelID: String?
    /// YouTube channels: uploads playlist ID.
    public let playlistID: String?
    /// Informational notice when the requested conversion will not be applied.
    public let reencodingNotice: String?

    enum CodingKeys: String, CodingKey {
        case paused, episodes
        case batchID = "batch_id"
        case totalEpisodes = "total_episodes"
        case episodeJobs = "episode_jobs"
        case totalVideos = "total_videos"
        case videoJobs = "video_jobs"
        case channelID = "channel_id"
        case playlistID = "playlist_id"
        case reencodingNotice = "reencoding_notice"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        batchID = try c.decode(String.self, forKey: .batchID)
        totalEpisodes = c.lenient(Int.self, forKey: .totalEpisodes)
        paused = c.lenient(Bool.self, forKey: .paused)
        episodes = c.lenient([BatchEpisode].self, forKey: .episodes)
        episodeJobs = c.lenient([String].self, forKey: .episodeJobs)
        totalVideos = c.lenient(Int.self, forKey: .totalVideos)
        videoJobs = c.lenient([String].self, forKey: .videoJobs)
        channelID = c.lenient(String.self, forKey: .channelID)
        playlistID = c.lenient(String.self, forKey: .playlistID)
        reencodingNotice = c.lenient(String.self, forKey: .reencodingNotice)
    }

    /// Job IDs of the batch, whichever field the response used.
    public var jobIDs: [String] {
        videoJobs ?? episodeJobs ?? episodes?.map(\.jobID) ?? []
    }
}

/// An episode of a Spotify show batch.
public struct BatchEpisode: Decodable, Sendable, Hashable {
    public let jobID: String
    public let url: String?
    public let title: String?
    /// Episode description (JSON field `description`).
    public let contentDescription: String?
    public let releaseDate: String?

    enum CodingKeys: String, CodingKey {
        case url, title
        case jobID = "job_id"
        case contentDescription = "description"
        case releaseDate = "release_date"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        jobID = try c.decode(String.self, forKey: .jobID)
        url = c.lenient(String.self, forKey: .url)
        title = c.lenient(String.self, forKey: .title)
        contentDescription = c.lenient(String.self, forKey: .contentDescription)
        releaseDate = c.lenient(String.self, forKey: .releaseDate)
    }
}

/// Response of `DELETE /jobs/{id}`.
public struct CancelJobResult: Decodable, Sendable, Hashable {
    public let message: String?
    public let jobID: String
    /// `cancelled` when the job was still queued, `cancelling` when it was in flight.
    public let status: CancellationStatus

    enum CodingKeys: String, CodingKey {
        case message, status
        case jobID = "job_id"
    }
}

/// Response of `POST /jobs/{id}/retry`.
public struct RetryJobResult: Decodable, Sendable, Hashable {
    /// ID of the new job.
    public let jobID: String
    /// ID of the original job, which is left unchanged.
    public let originalJobID: String
    public let message: String?
    /// Informational notice when the requested conversion will not be applied.
    public let reencodingNotice: String?

    enum CodingKeys: String, CodingKey {
        case message
        case jobID = "job_id"
        case originalJobID = "original_job_id"
        case reencodingNotice = "reencoding_notice"
    }
}

/// Response of `DELETE /jobs/{id}/file`.
public struct DeleteJobFileResult: Decodable, Sendable, Hashable {
    public let message: String?
    public let jobID: String
    /// Key deleted by the single-file path.
    public let deletedKey: String?
    /// Number of clip files deleted by the multi-clip path.
    public let deletedFiles: Int?

    enum CodingKeys: String, CodingKey {
        case message
        case jobID = "job_id"
        case deletedKey = "deleted_key"
        case deletedFiles = "deleted_files"
    }
}
