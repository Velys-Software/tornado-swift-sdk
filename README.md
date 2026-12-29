# Tornado API Swift SDK

Every method, option and default: [REFERENCE.md](https://github.com/Velys-Software/tornado-swift-sdk/blob/main/REFERENCE.md).

Official Swift client for [Tornado API](https://tornadoapi.io): send a YouTube or Spotify URL, and the video or audio file is delivered to your own storage (S3-compatible, Azure Blob, Google Cloud Storage, Alibaba OSS).

- Swift 5.9+, `async`/`await`, `Codable`, no dependencies
- macOS 12+, iOS 15+ (version 0.1.0 does not compile on Linux)
- Typed requests, responses and errors; automatic retries on `429` and `5xx` honoring `Retry-After`
- Webhook verification helpers

Product page: [YouTube Downloader API](https://tornadoapi.io/youtube-downloader-api) · API documentation: [docs.tornadoapi.io](https://docs.tornadoapi.io)

## Installation

Add the package to `Package.swift`:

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

In Xcode: **File › Add Package Dependencies…** and enter the repository URL. Swift Package Manager fetches the package from this GitHub repository. Registry package coming soon.

## Quick start

```swift
import Foundation
import TornadoAPI

let tornado = TornadoClient(apiKey: ProcessInfo.processInfo.environment["TORNADO_API_KEY"] ?? "")

let result = try await tornado.createJob(CreateJobRequest(
    url: "https://www.youtube.com/watch?v=VIDEO_ID",
    format: .mp4,
    maxResolution: .p1080
))
print("Job:", result.jobID ?? "batch \(result.batch?.batchID ?? "?")")
```

Keep the key out of source code. The SDK never prints it: it is absent from `print`, `dump`, debugger descriptions and error messages.

## Waiting for a job

`waitForJob` polls `GET /jobs/{id}` until the status is final, with a maximum wait:

```swift
guard let jobID = result.jobID else { return }

do {
    let job = try await tornado.waitForJob(id: jobID, pollInterval: 3, timeout: 900)
    switch job.status {
    case .completed:
        print("Delivered:", job.s3URL ?? "-")      // use the URL unchanged, query string included
    case .warning where job.failureKind == .ageRestricted:
        print("Age-restricted: outcome recorded, not retried")
    case .failed, .warning, .skipped:
        print("No file:", job.failureKind?.rawValue ?? "-", job.error ?? "")
    default:
        print("Ended with status", job.status)
    }
} catch TornadoError.jobWaitTimedOut(let last, _) {
    print("Still \(last.status) (\(last.step ?? "-")); poll again later")
}
```

Branch on `status` and `failureKind`, not on the text of `error`, which can change.

A playlist (`list=PL…`, `UU…`, `OL…`), a channel URL or a Spotify show creates a batch of jobs. Follow it with `getBatch(id:)` or `waitForBatch(id:)`.

`createJob` answers once the playlist, channel or show has been listed, which can take minutes when it is large. Send it from a client with a long `requestTimeout` (see below). Beyond about 2 minutes, a gateway can answer `5xx` while the batch is still created: look for its jobs with `listJobs` before sending the request again.

`timeout` covers the whole wait, reads and retries included. When no status could be read before it, the error is `TornadoError.network` with the code `.timedOut`.

## Other operations

```swift
// Up to 100 jobs sharing the same options
let request = BulkJobRequest(
    jobs: ["https://www.youtube.com/watch?v=VIDEO_ID_2",
           BulkJobItem(url: "https://www.youtube.com/watch?v=VIDEO_ID_3", filename: "clip-2")],
    folder: "audio", format: .m4a, audioOnly: true
)
let bulk = try await tornado.createBulkJobs(request)
for jobID in bulk.jobIDs { print("Created:", jobID) }

// Positions in `jobs` of the items that could not be queued: send only those again
let rejected = bulk.rejectedJobs ?? []
if !rejected.isEmpty {
    var again = request
    again.jobs = request.jobs.enumerated().filter { rejected.contains($0.offset) }.map(\.element)
    let second = try await tornado.createBulkJobs(again)
    print("Created:", second.jobIDs, "Still rejected:", second.rejectedJobs ?? [])
}

let page = try await tornado.listJobs(limit: 50, status: .failed)
if let failed = page.jobs.first {
    let retried = try await tornado.retryJob(id: failed.id)  // creates a new job
    print("Retried as:", retried.jobID)
}
if let jobID = bulk.jobIDs.first {
    let cancelled = try await tornado.cancelJob(id: jobID)  // .cancelled or .cancelling
    print(cancelled.status)
}

let metadata = try await tornado.getMetadata(url: "https://www.youtube.com/watch?v=VIDEO_ID")
let short = try await tornado.isShort(url: "https://www.youtube.com/shorts/SHORT_ID")
let show = try await tornado.spotifyShowHasVideo(showID: "11VjrLJfoiNvgjjqov4RWh")
let usage = try await tornado.getUsage()
```

Paused Spotify show batches: `createJob` with `paused: true`, then `renameBatchJobs(id:renames:)` and `startBatch(id:)`. Inline storage: `CreateJobRequest(url:storage: .s3(S3Storage(...)))`; a saved destination: `storageProvider: .gcs`.

Some answers carry a notice. `reencodingNotice` says that the requested conversion will not be applied: read it on the results of `createBulkJobs` and `retryJob`, or create the job with `createJobWithNotice`. `contentNotice`, on a completed job, says that the file does not start at the beginning of the video.

## Errors and retries

Every failure is a `TornadoError`:

```swift
do {
    _ = try await tornado.getUsage()
} catch TornadoError.api(let error) {
    // HTTP status, stable code when the API sends one (e.g. "budget_paused"), message
    print(error.statusCode, error.code ?? "-", error.message)
    if let billingURL = error.body?["billing_url"]?.stringValue { print(billingURL) }
} catch TornadoError.network(let urlError) {
    print("No response:", urlError.code)
}
```

`RetryPolicy` (in `TornadoConfiguration`) retries `429` and `5xx` responses with a growing wait, or the wait given by `Retry-After`. Requests that create jobs (`createJob`, `createBulkJobs`, `retryJob`) are retried after a `503` that carries retry advice but not after another `5xx`, because such an error can follow a recorded write; set `retryJobCreationOnAmbiguousFailure` to change this. Once the API has confirmed a creation with a `2xx` status, it is never sent again: if the body is cut, `TornadoError.decoding` says that the job was created but its ID was lost.

`requestTimeout` is the longest time without any data in one attempt. On Linux, it is rounded up to a whole number of seconds.

```swift
let tornado = TornadoClient(apiKey: key, configuration: TornadoConfiguration(
    requestTimeout: 30,
    retryPolicy: RetryPolicy(maxRetries: 5, maxDelay: 30)
))
```

## Webhooks

Read the raw body and the headers in your HTTP framework, then:

```swift
import Foundation
import TornadoAPI

/// Returns the HTTP status to answer with.
func handleTornadoWebhook(headers: [String: String], body: Data) -> Int {
    // Organization endpoint (Dashboard › Webhooks) in "Simple key" mode:
    // compare the X-Tornado-Webhook-Key header with the key saved at creation.
    let expected = ProcessInfo.processInfo.environment["TORNADO_WEBHOOK_KEY"] ?? ""
    guard TornadoWebhook.isValidKey(in: headers, expected: expected) else { return 401 }
    guard let event = try? TornadoWebhook.decodeOrganizationEvent(body) else { return 400 }
    // Deduplicate event.deliveryID before acting.
    print(event.event, event.jobID ?? "-")
    return 200
}
```

Notifications sent to a job's `webhook_url` decode with `TornadoWebhook.decodeEvent(_:)`:

```swift
switch try TornadoWebhook.decodeEvent(body) {
case .jobCompleted(let done): print("Delivered", done.jobID, done.s3URL ?? "-")
case .jobFailed(let failure), .jobWarning(let failure): print(failure.failureKind?.rawValue ?? "-", failure.error ?? "")
case .jobSkipped(let skipped): print("Skipped:", skipped.reason ?? "")
case .batchCompleted(let batch): print("Batch", batch.batchID, batch.status)
default: break
}
```

When signing is enabled for your key, these notifications carry an `X-Tornado-Signature: t=<unix-seconds>,v1=<hex-hmac>` header. `TornadoWebhook.verifySignature` parses it, checks it against the raw body in constant time and enforces your replay window. The public documentation does not state the digest or the exact signed bytes, so you pass both from the signing contract of your webhook family:

```swift
try TornadoWebhook.verifySignature(
    payload: body,
    headers: headers,
    secret: signingSecret,                 // Data
    tolerance: 300,                        // your replay window, in seconds
    hmac: .sha256,                         // per your signing contract
    signedContent: { timestamp, payload in /* bytes defined by your signing contract */ payload }
)
```

`WebhookHMAC.sha256`, `.sha384` and `.sha512` use CryptoKit and exist on Apple platforms only. On Linux, add [swift-crypto](https://github.com/apple/swift-crypto) to your own package and pass `WebhookHMAC { key, message in Data(HMAC<SHA256>.authenticationCode(for: message, using: SymmetricKey(data: key))) }`. The simple-key check needs no cryptography library. Both checks take all the headers of the request and ignore the case of their names.

## Development

```bash
swift build
swift test
```

The tests run against a simulated server (`URLProtocol`) and a real HTTP server on a loopback port; they never call the real API.

## Links

- [Tornado API](https://tornadoapi.io)
- [YouTube Downloader API](https://tornadoapi.io/youtube-downloader-api)
- [API documentation](https://docs.tornadoapi.io)

## Content and rights

Only submit content you own, have licensed, or are otherwise authorized to use. A public URL does not grant the right to copy or reuse its content. Use of the API is subject to the [Terms of Service](https://tornadoapi.io/terms) and the [Acceptable Use Policy](https://tornadoapi.io/acceptable-use). Rights holders can report content at [tornadoapi.io/notice-and-takedown](https://tornadoapi.io/notice-and-takedown).

## License

MIT, see [LICENSE](LICENSE).
