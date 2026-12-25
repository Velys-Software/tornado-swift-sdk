import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// HTTP server on a loopback port, for what a `URLProtocol` cannot simulate:
/// silence, dropped connections and real redirects.
final class LocalServer: @unchecked Sendable {
    private let lock = NSLock()
    private let listener: Int32
    private var received: [String] = []
    private var open: Set<Int32> = []
    let baseURL: URL

    /// Every request received, as text.
    var requests: [String] {
        lock.lock(); defer { lock.unlock() }
        return received
    }

    /// - Parameter respond: Returns the raw answer to the request of the given rank
    ///   (from 0), or `nil` to stay silent. The connection is closed after an answer,
    ///   unless the answer says `Connection: keep-alive`.
    ///   A partial answer needs the `Content-Type` that the API sends: without it, URLSession
    ///   on Apple platforms holds the response back while it guesses the type from the body.
    init(respond: @escaping @Sendable (Int, String) -> String?) throws {
        signal(SIGPIPE, SIG_IGN)
        #if canImport(Glibc)
        let descriptor = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let descriptor = socket(AF_INET, SOCK_STREAM, 0)
        #endif
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        let size = socklen_t(MemoryLayout<sockaddr_in>.size)
        var length = size
        let ready = withUnsafeMutablePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                bind(descriptor, $0, size) == 0 && listen(descriptor, 16) == 0
                    && getsockname(descriptor, $0, &length) == 0
            }
        }
        guard ready else { throw URLError(.cannotConnectToHost) }
        listener = descriptor
        baseURL = URL(string: "http://127.0.0.1:\(UInt16(bigEndian: address.sin_port))")!
        Thread.detachNewThread { [self] in
            while true {
                let connection = accept(descriptor, nil, nil)
                guard connection >= 0 else { return }
                Thread.detachNewThread { [self] in serve(connection, respond) }
            }
        }
    }

    func stop() {
        shutdown(listener, Int32(SHUT_RDWR))
        close(listener)
        lock.lock(); defer { lock.unlock() }
        open.forEach { _ = shutdown($0, Int32(SHUT_RDWR)) }
    }

    static func answer(_ status: Int, _ body: String = "", headers: [String] = [], keepAlive: Bool = false) -> String {
        (["HTTP/1.1 \(status) Status", "Content-Type: application/json", "Content-Length: \(body.utf8.count)",
          "Connection: \(keepAlive ? "keep-alive" : "close")"] + headers)
            .joined(separator: "\r\n") + "\r\n\r\n" + body
    }

    private func serve(_ connection: Int32, _ respond: (Int, String) -> String?) {
        lock.lock()
        open.insert(connection)
        lock.unlock()
        while true {
            let request = Self.readRequest(connection)
            if request.isEmpty { break }
            lock.lock()
            let rank = received.count
            received.append(request)
            lock.unlock()
            guard let answer = respond(rank, request) else { continue }
            let bytes = Array(answer.utf8)
            _ = send(connection, bytes, bytes.count, 0)
            guard answer.contains("Connection: keep-alive") else { break }
        }
        lock.lock(); defer { lock.unlock() }
        open.remove(connection)
        _ = close(connection)
    }

    /// Reads the headers, then as many body bytes as `Content-Length` announces.
    private static func readRequest(_ connection: Int32) -> String {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = recv(connection, &buffer, buffer.count, 0)
            guard count > 0 else { break }
            data.append(contentsOf: buffer[0..<count])
            let text = String(decoding: data, as: UTF8.self)
            guard let end = text.range(of: "\r\n\r\n") else { continue }
            let announced = text[..<end.lowerBound].lowercased().components(separatedBy: "\r\n")
                .first { $0.hasPrefix("content-length:") }
                .flatMap { Int($0.dropFirst(15).trimmingCharacters(in: .whitespaces)) } ?? 0
            if text[end.upperBound...].utf8.count >= announced { break }
        }
        return String(decoding: data, as: UTF8.self)
    }
}
