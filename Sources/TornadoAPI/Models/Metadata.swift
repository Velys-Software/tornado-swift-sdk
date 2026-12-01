import Foundation

/// Response of `POST /metadata`. Every field can be `nil` when the source does not expose it.
public struct VideoMetadata: Decodable, Sendable, Hashable {
    public let title: String?
    /// Duration in seconds.
    public let duration: Double?
    public let width: Int?
    public let height: Int?
    /// Platform name, for example `"YouTube"`.
    public let extractor: String?
    public let uploader: String?
    /// Thumbnail URL.
    public let thumbnail: String?
    /// Description from the source (JSON field `description`).
    public let contentDescription: String?
    public let viewCount: Int64?
    public let likeCount: Int64?
    /// Upload date, `YYYYMMDD`.
    public let uploadDate: String?
    /// Approximate source size in bytes. Not a bound on the encoded output size.
    public let filesizeApprox: Int64?

    enum CodingKeys: String, CodingKey {
        case title, duration, width, height, extractor, uploader, thumbnail
        case contentDescription = "description"
        case viewCount = "view_count"
        case likeCount = "like_count"
        case uploadDate = "upload_date"
        case filesizeApprox = "filesize_approx"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        title = c.lenient(String.self, forKey: .title)
        duration = c.lenient(Double.self, forKey: .duration)
        width = c.lenient(Int.self, forKey: .width)
        height = c.lenient(Int.self, forKey: .height)
        extractor = c.lenient(String.self, forKey: .extractor)
        uploader = c.lenient(String.self, forKey: .uploader)
        thumbnail = c.lenient(String.self, forKey: .thumbnail)
        contentDescription = c.lenient(String.self, forKey: .contentDescription)
        viewCount = c.lenient(Int64.self, forKey: .viewCount)
        likeCount = c.lenient(Int64.self, forKey: .likeCount)
        uploadDate = c.lenient(String.self, forKey: .uploadDate)
        filesizeApprox = c.lenient(Int64.self, forKey: .filesizeApprox)
    }
}

/// Response of `POST /is-short`.
public struct ShortClassification: Decodable, Sendable, Hashable {
    /// `true` when the video is vertical (height greater than width).
    public let isShort: Bool
    public let videoType: VideoType
    /// Width of the best available format. `nil` for a live stream with no video format yet.
    public let width: Int?
    public let height: Int?
    /// `height / width`; above `1.0` means vertical.
    public let aspectRatio: Double?
    /// Duration in seconds, informational only.
    public let durationSeconds: Int?

    enum CodingKeys: String, CodingKey {
        case width, height
        case isShort = "is_short"
        case videoType = "video_type"
        case aspectRatio = "aspect_ratio"
        case durationSeconds = "duration_seconds"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isShort = try c.decode(Bool.self, forKey: .isShort)
        videoType = try c.decode(VideoType.self, forKey: .videoType)
        width = c.lenient(Int.self, forKey: .width)
        height = c.lenient(Int.self, forKey: .height)
        aspectRatio = c.lenient(Double.self, forKey: .aspectRatio)
        durationSeconds = c.lenient(Int.self, forKey: .durationSeconds)
    }
}

/// Response of `GET /spotify/show/{id}/hasVideo`.
public struct SpotifyShowVideoAvailability: Decodable, Sendable, Hashable {
    public let showID: String
    /// `true` when at least one episode exposes a video variant.
    public let hasVideo: Bool
    public let episodesScanned: Int?
    public let totalEpisodes: Int?
    /// `true` when the answer is authoritative. When `false`, `hasVideo == false` only
    /// means no video episode was seen in the portion inspected.
    public let determinate: Bool
    /// `true` when served from the server-side cache (not billed).
    public let cached: Bool?

    enum CodingKeys: String, CodingKey {
        case determinate, cached
        case showID = "show_id"
        case hasVideo = "has_video"
        case episodesScanned = "episodes_scanned"
        case totalEpisodes = "total_episodes"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        showID = try c.decode(String.self, forKey: .showID)
        hasVideo = try c.decode(Bool.self, forKey: .hasVideo)
        determinate = try c.decode(Bool.self, forKey: .determinate)
        episodesScanned = c.lenient(Int.self, forKey: .episodesScanned)
        totalEpisodes = c.lenient(Int.self, forKey: .totalEpisodes)
        cached = c.lenient(Bool.self, forKey: .cached)
    }
}
