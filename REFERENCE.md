# Tornado Swift SDK reference

Describes version 0.1.1 of the SDK.

This page lists the main types and methods of the SDK. For a guided introduction, read the [README](README.md). For the meaning of every API field, read the [API documentation](https://docs.tornadoapi.io).

## Contents

- [Installation](#installation)
- [Client and options](#client-and-options)
- [Methods](#methods)
- [Job options](#job-options)
- [Job fields](#job-fields)
- [Waiting for completion](#waiting-for-completion)
- [Bulk requests and batches](#bulk-requests-and-batches)
- [Errors](#errors)
- [Retries and timeouts](#retries-and-timeouts)
- [Webhooks](#webhooks)
- [Examples](#examples)
- [Development and tests](#development-and-tests)
- [Publishing](#publishing)

## Installation

```swift
dependencies: [
    .package(url: "https://github.com/Velys-Software/tornado-swift-sdk.git", from: "0.1.1"),
],
targets: [
    .target(name: "MyApp", dependencies: [
        .product(name: "TornadoAPI", package: "tornado-swift-sdk"),
    ]),
]
```

- Module `TornadoAPI`, version 0.1.1, Swift tools 5.9.
- macOS 12, iOS 15 or later, and Linux. No dependency.

## Client and options

```swift
import Foundation
import TornadoAPI

let key = ProcessInfo.processInfo.environment["TORNADO_API_KEY"] ?? ""
let tornado = TornadoClient(apiKey: key)

let custom = TornadoClient(apiKey: key, configuration: TornadoConfiguration(
    requestTimeout: 30,
    retryPolicy: RetryPolicy(maxRetries: 5)
))
```

| Setting | Default | Meaning |
|---|---|---|
| `apiKey` | required | API key, sent in the `x-api-key` header |
| `TornadoConfiguration.baseURL` | `https://api.tornadoapi.io` | API base URL |
| `TornadoConfiguration.requestTimeout` | 60 seconds | Longest time without any data in one HTTP attempt. On Linux, rounded up to a whole number of seconds |
| `TornadoConfiguration.retryPolicy` | `RetryPolicy()` | See [Retries and timeouts](#retries-and-timeouts) |
| `sessionConfiguration` | ephemeral | `URLSessionConfiguration`, for example to set a proxy on Apple platforms. On Linux this proxy setting is ignored: set the `https_proxy` environment variable instead |

The client can be shared between tasks. The key does not appear in descriptions, dumps or errors. The SDK reads no environment variable by itself.

## Methods

Every method is `async throws`.

| Method | Route | Returns |
|---|---|---|
| `createJob(_ request: CreateJobRequest)`, `createJob(url:)` | `POST /jobs` | `CreateJobResult` |
| `createJobWithNotice(_ request: CreateJobRequest)` | `POST /jobs` | `JobCreation` |
| `getJob(id:)` | `GET /jobs/{id}` | `Job` |
| `listJobs(limit:offset:status:)` | `GET /jobs` | `JobPage` |
| `cancelJob(id:)` | `DELETE /jobs/{id}` | `CancelJobResult` |
| `retryJob(id:)` | `POST /jobs/{id}/retry` | `RetryJobResult` |
| `deleteJobFile(id:storage:)` | `DELETE /jobs/{id}/file` | `DeleteJobFileResult` |
| `waitForJob(id:pollInterval:timeout:)` | polls `GET /jobs/{id}` | `Job` |
| `createBulkJobs(_ request: BulkJobRequest)` | `POST /jobs/bulk` | `BulkJobResult` |
| `getBatch(id:)` | `GET /batch/{id}` | `Batch` |
| `renameBatchJobs(id:renames:)` | `PATCH /batch/{id}/jobs` | `BatchRenameResult` |
| `startBatch(id:)` | `POST /batch/{id}/start` | `BatchStartResult` |
| `waitForBatch(id:pollInterval:timeout:)` | polls `GET /batch/{id}` | `Batch` |
| `getMetadata(url:)` | `POST /metadata` | `VideoMetadata` |
| `isShort(url:)` | `POST /is-short` | `ShortClassification` |
| `spotifyShowHasVideo(showID:)` | `GET /spotify/show/{id}/hasVideo` | `SpotifyShowVideoAvailability` |
| `getUsage()` | `GET /usage` | `Usage` |

The parameters of `listJobs` are optional, and so is `storage` in `deleteJobFile`.

`CreateJobResult` is an enum: `.job(id:)` or `.batch(BatchCreation)`. The properties `jobID` and `batch` read it without a switch. `BatchCreation.jobIDs` lists the children. `createJobWithNotice` sends the same request as `createJob` and returns this enum in `result`, with `reencodingNotice`, set when the conversion asked for will not be applied.

The SDK does not manage account settings (saved destinations, notifications); use the dashboard.

## Job options

Pass these to the initializer of `CreateJobRequest` or `BulkJobRequest`, or set the properties.

| Option | API field | Bulk | Meaning |
|---|---|---|---|
| `format` | `format` | yes | Output container: `mp4`, `mkv`, `webm`, `mov`, `m4a`, `mp3`, `ogg`, `opus` |
| `videoCodec` | `video_codec` | yes | `copy`, `h264`, `h265`, `hevc`, `vp9`, `vp8` |
| `audioCodec` | `audio_codec` | yes | `copy`, `aac`, `opus`, `mp3`, `vorbis` |
| `audioBitrate` | `audio_bitrate` | yes | Audio bitrate, for example `192k` |
| `videoQuality` | `video_quality` | yes | CRF value, 0 to 51 (lower is better); used only when the video codec is not `copy` |
| `qualityPreset` | `quality_preset` | yes | `highest`, `high`, `medium`, `low`, `lowest` |
| `maxResolution` | `max_resolution` | yes | `best`, `2160`, `1440`, `1080`, `720`, `480`, `360`, `240`, `144`, `lowest` |
| `filename` | `filename` | per item | Output file name; for bulk, set it on each item |
| `folder` | `folder` | yes | Folder prefix of the delivered file |
| `audioOnly` | `audio_only` | yes | Deliver audio only; set the format explicitly |
| `downloadSubtitles` | `download_subtitles` | yes | Also deliver subtitles |
| `downloadThumbnail` | `download_thumbnail` | yes | Also deliver the thumbnail. Do not rely on it for YouTube: the job can complete without one |
| `clipStart` | `clip_start` | yes | Start of a single clip, for example `00:01:30` |
| `clipEnd` | `clip_end` | yes | End of a single clip |
| `clips` | `clips` | no | Several clips (1 to 100) from one source; cannot be combined with the single clip fields |
| `liveRecording` | `live_recording` | yes | Record a live stream |
| `liveFromStart` | `live_from_start` | yes | Record the live stream from its beginning |
| `maxDuration` | `max_duration` | yes | Maximum recording time of a live stream, in seconds. On-demand videos are delivered, and billed, in full |
| `waitForVideo` | `wait_for_video` | yes | Wait for a scheduled stream |
| `webhookURL` | `webhook_url` | yes | URL that receives the job notifications |
| `enableProgressWebhook` | `enable_progress_webhook` | no | Also send `progress` notifications |
| `storage` | `storage` | no | Destination credentials for this job only |
| `storageProvider` | `storage_provider` | no | Use a destination saved on your account; exclusive with inline storage |
| `paused` | `paused` | no | Create a Spotify show batch without starting it |
| `cookies` | `cookies` | no | Cookies used for this job, treated as a secret |

Types such as `OutputFormat`, `VideoCodec` and `VideoResolution` have constants (`.mp4`, `.h264`, `.p1080`) and also accept a string literal for a value added later.

`clips` is an array of `ClipRange(start:end:)`. `storage` is an `InlineStorage` case:

- `.s3(S3Storage(endpoint:bucket:region:accessKey:secretKey:))`
- `.blob(AzureBlobStorage(accountName:container:accountKey:sasToken:))`
- `.gcs(GCSStorage(projectID:bucket:serviceAccountJSON:))`
- `.oss(OSSStorage(endpoint:bucket:accessKeyID:accessKeySecret:))`

Each structure also accepts `folderPrefix` and `baseFolder`.

## Job fields

The main properties of `Job` are:

| Field | Meaning |
|---|---|
| `id` | Job ID |
| `status` | Current status, see [Waiting for completion](#waiting-for-completion) |
| `step` | Processing step while the job runs |
| `s3URL` | Delivery URL of the main file; use it unchanged, query string included. Filled by `getJob` and `waitForJob`, empty in `listJobs` |
| `s3Key` | Storage key of the main file. Filled by `listJobs` only, empty after `getJob` and `waitForJob` |
| `subtitleURL` | Delivery URL of the subtitles |
| `thumbnailURL` | Delivery URL of the thumbnail |
| `clipFiles` | One entry per clip, in request order |
| `contentNotice` | Set on a full-video job whose file starts later than the video, because the first part of a live replay could not be retrieved |
| `reencodingNotice` | Set when the file was delivered without the conversion asked for |
| `fileSize` | Size of the delivered file, in bytes |
| `error` | Human-readable reason; the text can change |
| `errorType` | `error` or `warning` |
| `failureKind` | Stable reason code, for example `private` or `geo_blocked` |
| `failure` | Details of the typed failure |
| `title` | Title of the source |
| `batchID` | Parent batch, if any |
| `requestedQuality` | Quality requested |
| `actualQuality` | Quality delivered |
| `createdAt` | Creation time (Unix milliseconds) |
| `finishedAt` | End time (Unix milliseconds) |
| `webhookStatus` | State of the notification delivery |

`metrics` holds the timing measurements and `options` the options sent at creation. `downloadURL`, `createdDate` and `finishedDate` convert values to `URL` and `Date`. An informational field with an unexpected type is read as `nil`, so it does not make the response unreadable.

## Waiting for completion

`waitForJob` and `waitForBatch` poll until a final status, then return the value, whatever that status is. A failed job is not thrown: check `status`.

| Status | Final | Meaning |
|---|---|---|
| `Pending` | no | Queued |
| `Processing` | no | In progress |
| `Completed` | yes | The file was delivered |
| `Failed` | yes | Technical failure, destination refusal or account refusal |
| `Warning` | yes | The content cannot be delivered (private, geo-blocked, and so on) |
| `Skipped` | yes | The job was skipped |
| `Cancelled` | yes | Cancelled through the API |
| `CancelledByAdmin` | yes | Cancelled by Tornado |

| Method | `pollInterval` | `timeout` |
|---|---|---|
| `waitForJob` | 3 seconds | 600 seconds |
| `waitForBatch` | 10 seconds | 3600 seconds |

When the time is over, the method throws `TornadoError.jobWaitTimedOut(lastKnown:timeout:)` or `TornadoError.batchWaitTimedOut(lastKnown:timeout:)`, with the last state read. If no read succeeded, it throws `TornadoError.network` with the code `.timedOut`. The limit also bounds the reads and their retries; only the last read can pass it, by about 1 second. `JobStatus.isFinal` gives the same test; `.unknown` is not final.

## Bulk requests and batches

A bulk request and a batch are different things:

- A **bulk request** submits 1 to 100 URLs that share the same options. Its `batch_id` groups the jobs, but it cannot be read with `GET /batch/{id}`: follow each returned job ID. The API can accept only part of the list: compare the returned total with the number of URLs you sent. `rejectedJobs` then gives the positions, from 0, of the items to submit again. It is `nil` when every item was accepted.
- A **batch** is created by the API when the URL of a job is a playlist, a channel or a Spotify show. It has its own status and counters. A video link that also names a playlist (`watch?v=…&list=PL…`) counts as a playlist: every video is downloaded, and each one is billed.

| Batch status | Meaning |
|---|---|
| `paused` | Created with the paused option, not started |
| `processing` | Children are running |
| `completed` | Every child succeeded |
| `finished` | Every child is done, some failed or were skipped |

Each item of `BulkJobRequest.jobs` is a string literal or `BulkJobItem(url:filename:)`. The client does not check the limit of 100 jobs; the API does.

`Batch.isFinished` is true when the status is `completed` or `finished`, or when `processedEpisodes` reaches the total. `renameBatchJobs` takes `BatchRename(jobID:filename:)` values and works on a paused batch only.

## Errors

| `TornadoError` case | Meaning |
|---|---|
| `.api(TornadoAPIError)` | HTTP error |
| `.network(URLError)` | No complete HTTP response, or a wait that reached its limit before any read succeeded |
| `.decoding(DecodingFailure)` | A success response could not be decoded. After a creation call, the job exists but its ID is lost |
| `.jobWaitTimedOut(lastKnown:timeout:)` | `waitForJob` reached its limit |
| `.batchWaitTimedOut(lastKnown:timeout:)` | `waitForBatch` reached its limit |
| `.invalidArgument(String)` | An argument was refused before sending |

`TornadoAPIError` has `statusCode`, `code` (stable API code, when sent), `message`, `retryAfter`, `body`, `rawBody` (up to 4 KiB), `method`, `path`, `errorField` and `isRetryable`. There is one type for every HTTP status: test `statusCode` or `code`. A cancelled task throws the standard `CancellationError`.

Branch on the status and on the failure kind, not on the text of the error.

## Retries and timeouts

| `RetryPolicy` property | Default |
|---|---|
| `maxRetries` | 3 |
| `initialDelay` | 0.5 second |
| `multiplier` | 2 |
| `maxDelay` | 60 seconds |
| `jitter` | `true`: each computed wait is between 50% and 100% of its value |
| `retryJobCreationOnAmbiguousFailure` | `false` |

| Situation | Reads and repeatable calls | `createJob`, `createJobWithNotice`, `createBulkJobs`, `retryJob` |
|---|---|---|
| 429 | retried | retried |
| 503 with a delay given by the API | retried | retried |
| Other 5xx | retried | not retried, unless the option is on |
| Timeout or lost connection | retried | not retried, unless the option is on |
| Connection not opened | retried | retried |

Turning the option on can create a job twice. A delay given by the API (`Retry-After` in seconds or as a date, or `retry_after` in the body) replaces the computed wait. When it is longer than `maxDelay`, the error is thrown at once. `RetryPolicy.none` disables retries.

Once a success status has arrived for a creation, nothing is sent again, even with the option on and even if the rest of the answer is cut. The error is `TornadoError.decoding`: find the job with `listJobs`.

When the answer to `cancelJob` or `deleteJobFile` is lost, the next attempt can get a 400 because the first one worked. `cancelJob` then reads the job once and succeeds if it is `Cancelled`. `deleteJobFile` throws the first failure, not the misleading 400.

A redirect to another origin is refused, so the API key is never sent there. A redirect that would change the method of the request is refused too. On Linux, only `GET` requests follow a redirect.

**Before you submit again after an error:** an error without a response does not prove that nothing was created. The API can keep creating jobs, for example for a long channel, after the client gave up. Look at `listJobs` first, because a second submission is downloaded and billed too. The jobs of a batch carry its batch ID.

**Large playlists, channels and shows** can take minutes to list, and the API answers only once the list is complete. Use a client created with `requestTimeout: 120` for that call. Beyond about 2 minutes, a gateway can answer 5xx while the batch is still being created.

The end of a wait does not stop the job: it continues on the server. [Cancelling a job](https://docs.tornadoapi.io/api-reference/jobs/cancel) while it downloads is billed for the data already downloaded.

## Webhooks

Tornado has two families of notifications. Endpoints created for an organization in the dashboard use one of two modes, chosen there: a shared key in the `X-Tornado-Webhook-Key` header, or an HMAC signature in `X-Tornado-Signature`. In signature mode the shared key is not sent, so check the mode of your endpoint first. Notifications sent to the `webhook_url` of a job can carry an `X-Tornado-Signature` header of the form `t=<unix-seconds>,v1=<hex-hmac>` when signing is enabled for your key.

| Family | Event | Sent when |
|---|---|---|
| Job (`type`) | `job_processing` | The job started |
| Job | `job_completed` | The file was delivered |
| Job | `job_failed` | The job ended as `Failed` |
| Job | `job_warning` | The job ended as `Warning` |
| Job | `job_skipped` | The job ended as `Skipped` |
| Job | `progress` | The stage changed, only with the progress option |
| Job | `batch_completed` | Every child of a batch is done |
| Organization (`event`) | `job.completed` | A job completed |
| Organization | `job.failed` | A job failed or ended with a warning |

| Static member of `TornadoWebhook` | Role |
|---|---|
| `isValidKey(in:expected:)` | Finds the key in all the headers of the request, whatever the case of their names, and compares it in constant time; returns a boolean |
| `isValidKey(_:expected:)` | Same check on the value of the header |
| `parseSignatureHeader(_:)` | Returns a `WebhookSignature` |
| `verifySignature(payload:headers:secret:tolerance:hmac:signedContent:now:)` | Finds the signature in all the headers of the request, then checks the HMAC and the age of the timestamp |
| `verifySignature(payload:header:secret:tolerance:hmac:signedContent:now:)` | Same check on the value of the header |
| `decodeEvent(_:)` | Decodes a job event into the `WebhookEvent` enum |
| `decodeOrganizationEvent(_:)` | Decodes an `OrganizationWebhookEvent` |
| `keyHeaderName`, `signatureHeaderName` | Header names |

`verifySignature` needs the HMAC function (`hmac`) and a closure that builds the signed bytes (`signedContent`). Take both from the signing contract of your key. `WebhookHMAC.sha256`, `.sha384` and `.sha512` exist on Apple platforms; on Linux, build a `WebhookHMAC` with a cryptography package. A refused signature throws a `WebhookVerificationError`.

Deliveries can be repeated. Deduplicate job events by event type and job ID (batch ID for `batch_completed`), and organization events by `delivery_id`. Answer with a 2xx status quickly and do long work in the background.

## Examples

Create a job and wait for it:

```swift
let result = try await tornado.createJob(CreateJobRequest(
    url: "https://www.youtube.com/watch?v=VIDEO_ID",
    format: .mp4,
    maxResolution: .p1080
))

if let jobID = result.jobID {
    do {
        let job = try await tornado.waitForJob(id: jobID, timeout: 900)
        print(job.status == .completed ? job.s3URL ?? "-" : job.error ?? "\(job.status)")
    } catch TornadoError.jobWaitTimedOut(let last, _) {
        print("Still \(last.status)")
    }
}
```

Submit several URLs:

```swift
let request = BulkJobRequest(
    jobs: ["https://www.youtube.com/watch?v=VIDEO_ID",
           BulkJobItem(url: "https://www.youtube.com/watch?v=VIDEO_ID_2", filename: "second")],
    folder: "my-folder"
)
let bulk = try await tornado.createBulkJobs(request)
print(bulk.jobIDs)
let again = (bulk.rejectedJobs ?? []).map { request.jobs[$0] }  // submit these again
```

Verify an organization webhook (endpoint in shared key mode):

```swift
import Foundation
import TornadoAPI

func handle(headers: [String: String], body: Data) -> Int {
    let expected = ProcessInfo.processInfo.environment["TORNADO_WEBHOOK_KEY"] ?? ""
    guard TornadoWebhook.isValidKey(in: headers, expected: expected) else { return 401 }
    guard let event = try? TornadoWebhook.decodeOrganizationEvent(body) else { return 400 }
    print(event.event, event.deliveryID, event.jobID ?? "-")
    return 200
}
```

## Development and tests

```bash
swift build
swift test
```

Tests use a simulated server (`MockURLProtocol`) and a local HTTP server, and never call the real API. `ReadmeExamplesTests.swift` covers the README examples, and `DocumentedFieldsTests.swift` compares the types with the fields of the API documentation. GitHub Actions runs them on macOS and on Linux (Swift 5.9 and the latest version).

| Path under `Sources/TornadoAPI/` | Content |
|---|---|
| `TornadoClient.swift` | Methods, retries, waits |
| `Configuration.swift` | `TornadoConfiguration`, `RetryPolicy` |
| `Models/` | Requests, responses, string values |
| `Errors.swift` | Errors |
| `Webhooks/` | Verification and events |
| `Internal/` | Transport and secret handling |

## Publishing

Swift Package Manager reads the versions from the Git tags of this repository: for example `0.1.1`, without a `v` prefix. Change `TornadoClient.version`, run the tests, then create the tag. The repository contains no release automation.
