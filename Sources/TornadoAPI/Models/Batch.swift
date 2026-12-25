import Foundation

/// A playlist, channel or Spotify show batch, as returned by `GET /batch/{id}`.
public struct Batch: Decodable, Sendable, Hashable {
    /// Batch UUID.
    public let id: String
    /// Original playlist or show URL (the field keeps its historical name).
    public let showURL: String?
    public let status: BatchStatus
    public let folder: String?
    public let totalEpisodes: Int
    public let completedEpisodes: Int
    public let failedEpisodes: Int
    /// Skipped children, counted separately from failures. `nil` when the response omits it.
    public let skippedEpisodes: Int?
    /// Job ID of each child.
    public let episodeJobs: [String]

    enum CodingKeys: String, CodingKey {
        case id, status, folder
        case showURL = "show_url"
        case totalEpisodes = "total_episodes"
        case completedEpisodes = "completed_episodes"
        case failedEpisodes = "failed_episodes"
        case skippedEpisodes = "skipped_episodes"
        case episodeJobs = "episode_jobs"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        status = try c.decode(BatchStatus.self, forKey: .status)
        showURL = c.lenient(String.self, forKey: .showURL)
        folder = c.lenient(String.self, forKey: .folder)
        totalEpisodes = try c.decode(Int.self, forKey: .totalEpisodes)
        completedEpisodes = try c.decode(Int.self, forKey: .completedEpisodes)
        failedEpisodes = try c.decode(Int.self, forKey: .failedEpisodes)
        skippedEpisodes = c.lenient(Int.self, forKey: .skippedEpisodes)
        episodeJobs = c.lenient([String].self, forKey: .episodeJobs) ?? []
    }

    /// Children that reached an end: completed + failed + skipped.
    public var processedEpisodes: Int {
        [failedEpisodes, skippedEpisodes ?? 0].reduce(completedEpisodes) { total, count in
            let (sum, overflow) = total.addingReportingOverflow(count)
            return overflow ? .max : sum
        }
    }

    /// `true` when the status is `completed` or `finished`, or when every child
    /// has been processed.
    public var isFinished: Bool {
        status == .completed || status == .finished
            || (totalEpisodes > 0 && processedEpisodes >= totalEpisodes)
    }
}

/// A rename operation for `PATCH /batch/{id}/jobs`.
public struct BatchRename: Encodable, Sendable, Hashable {
    /// Job UUID, which must belong to the batch.
    public var jobID: String
    /// New filename without extension.
    public var filename: String

    public init(jobID: String, filename: String) {
        self.jobID = jobID
        self.filename = filename
    }

    enum CodingKeys: String, CodingKey {
        case jobID = "job_id"
        case filename
    }
}

/// Response of `PATCH /batch/{id}/jobs`. Renames are processed individually,
/// so a success can contain errors and partial updates.
public struct BatchRenameResult: Decodable, Sendable, Hashable {
    public let updated: Int
    public let errors: [String]

    enum CodingKeys: String, CodingKey {
        case updated, errors
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        updated = try c.decode(Int.self, forKey: .updated)
        errors = c.lenient([String].self, forKey: .errors) ?? []
    }
}

/// Response of `POST /batch/{id}/start`.
public struct BatchStartResult: Decodable, Sendable, Hashable {
    public let batchID: String
    /// Jobs newly resumed or parked by this call; can be zero on a repeated start.
    public let startedJobs: Int
    public let status: BatchStatus

    enum CodingKeys: String, CodingKey {
        case status
        case batchID = "batch_id"
        case startedJobs = "started_jobs"
    }
}
