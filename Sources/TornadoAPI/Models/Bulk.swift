import Foundation

/// One item of a bulk request: a URL and an optional filename.
public struct BulkJobItem: Encodable, Sendable, Hashable, ExpressibleByStringLiteral {
    public var url: String
    /// Filename without extension. When omitted, the source title is used.
    public var filename: String?

    public init(url: String, filename: String? = nil) {
        self.url = url
        self.filename = filename
    }

    public init(stringLiteral value: String) {
        self.init(url: value)
    }
}

/// Body of `POST /jobs/bulk`: up to 100 jobs sharing the same options.
///
/// This route does not accept inline `storage`, `clips`, `cookies` or progress webhooks,
/// and it requires a direct API key.
public struct BulkJobRequest: Encodable, Sendable, Hashable {
    /// The jobs, at most 100.
    public var jobs: [BulkJobItem]
    public var folder: String?
    /// Output container. Default on this route: `mp4`; set `m4a` explicitly for audio-only M4A.
    public var format: OutputFormat?
    public var videoCodec: VideoCodec?
    public var audioCodec: AudioCodec?
    /// Audio bitrate: integer kilobits per second from `8k` through `512k`.
    public var audioBitrate: String?
    /// Video quality CRF, 0–51.
    public var videoQuality: Int?
    public var audioOnly: Bool?
    public var downloadSubtitles: Bool?
    public var downloadThumbnail: Bool?
    public var qualityPreset: QualityPreset?
    public var maxResolution: VideoResolution?
    public var clipStart: String?
    public var clipEnd: String?
    public var liveRecording: Bool?
    public var liveFromStart: Bool?
    public var maxDuration: Int?
    public var waitForVideo: Bool?
    /// Webhook URL applied to every job; each job sends its own webhook.
    public var webhookURL: String?

    public init(
        jobs: [BulkJobItem],
        folder: String? = nil,
        format: OutputFormat? = nil,
        videoCodec: VideoCodec? = nil,
        audioCodec: AudioCodec? = nil,
        audioBitrate: String? = nil,
        videoQuality: Int? = nil,
        audioOnly: Bool? = nil,
        downloadSubtitles: Bool? = nil,
        downloadThumbnail: Bool? = nil,
        qualityPreset: QualityPreset? = nil,
        maxResolution: VideoResolution? = nil,
        clipStart: String? = nil,
        clipEnd: String? = nil,
        liveRecording: Bool? = nil,
        liveFromStart: Bool? = nil,
        maxDuration: Int? = nil,
        waitForVideo: Bool? = nil,
        webhookURL: String? = nil
    ) {
        self.jobs = jobs
        self.folder = folder
        self.format = format
        self.videoCodec = videoCodec
        self.audioCodec = audioCodec
        self.audioBitrate = audioBitrate
        self.videoQuality = videoQuality
        self.audioOnly = audioOnly
        self.downloadSubtitles = downloadSubtitles
        self.downloadThumbnail = downloadThumbnail
        self.qualityPreset = qualityPreset
        self.maxResolution = maxResolution
        self.clipStart = clipStart
        self.clipEnd = clipEnd
        self.liveRecording = liveRecording
        self.liveFromStart = liveFromStart
        self.maxDuration = maxDuration
        self.waitForVideo = waitForVideo
        self.webhookURL = webhookURL
    }

    enum CodingKeys: String, CodingKey {
        case jobs, folder, format
        case videoCodec = "video_codec"
        case audioCodec = "audio_codec"
        case audioBitrate = "audio_bitrate"
        case videoQuality = "video_quality"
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
        case webhookURL = "webhook_url"
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(jobs, forKey: .jobs)
        try c.encodeIfPresent(folder, forKey: .folder)
        try c.encodeIfPresent(format, forKey: .format)
        try c.encodeIfPresent(videoCodec, forKey: .videoCodec)
        try c.encodeIfPresent(audioCodec, forKey: .audioCodec)
        try c.encodeIfPresent(audioBitrate, forKey: .audioBitrate)
        try c.encodeIfPresent(videoQuality, forKey: .videoQuality)
        try c.encodeIfPresent(audioOnly, forKey: .audioOnly)
        try c.encodeIfPresent(downloadSubtitles, forKey: .downloadSubtitles)
        try c.encodeIfPresent(downloadThumbnail, forKey: .downloadThumbnail)
        try c.encodeIfPresent(qualityPreset, forKey: .qualityPreset)
        try c.encodeIfPresent(maxResolution, forKey: .maxResolution)
        try c.encodeIfPresent(clipStart, forKey: .clipStart)
        try c.encodeIfPresent(clipEnd, forKey: .clipEnd)
        try c.encodeIfPresent(liveRecording, forKey: .liveRecording)
        try c.encodeIfPresent(liveFromStart, forKey: .liveFromStart)
        try c.encodeIfPresent(maxDuration, forKey: .maxDuration)
        try c.encodeIfPresent(waitForVideo, forKey: .waitForVideo)
        try c.encodeIfPresent(webhookURL, forKey: .webhookURL)
    }
}

/// Response of `POST /jobs/bulk`.
public struct BulkJobResult: Decodable, Sendable, Hashable {
    /// Grouping ID, for reference only: it is not a `/batch/{id}` resource.
    public let batchID: String
    /// Jobs accepted. Compare with the submitted count: individual enqueue failures
    /// can produce a smaller number.
    public let totalJobs: Int
    /// IDs of the created jobs. Follow each one with ``TornadoClient/getJob(id:)``.
    public let jobIDs: [String]
    /// Positions in the submitted `jobs` (from 0) of the items that could not be
    /// queued; submit them again. `nil` when every item was accepted.
    public let rejectedJobs: [Int]?
    /// Informational notice when the requested conversion will not be applied.
    public let reencodingNotice: String?

    enum CodingKeys: String, CodingKey {
        case batchID = "batch_id"
        case totalJobs = "total_jobs"
        case jobIDs = "job_ids"
        case rejectedJobs = "rejected_jobs"
        case reencodingNotice = "reencoding_notice"
    }
}
