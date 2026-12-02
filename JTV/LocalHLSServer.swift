import Foundation
import Network

/// A tiny loopback HTTP server that serves rewritten HLS
/// playlists to AVPlayer as ordinary network resources.
///
/// Why this exists: for the streamxx pattern, the rewritten
/// playlist played INSTANTLY in Safari on the user's phone when
/// it was served over the network (2026-11-14), while the same
/// bytes served through the custom-scheme resource loader never
/// played in five builds and the local-file form did not play
/// either. Every playlist that plays in this app arrives as a
/// network resource, so the player ladder serves the rewritten
/// playlist from 127.0.0.1 and hands AVPlayer a plain http URL —
/// the in-app replica of the proven shape. Only playlists are
/// served (tiny); segments are fetched by AVPlayer directly
/// from their public origin URLs, exactly as in Safari.
///
/// @unchecked Sendable: all mutable state lives on the serial
/// `queue` — the listener, its connections and every handler run
/// there and nowhere else.
final class LocalHLSServer: @unchecked Sendable {
    static let shared = LocalHLSServer()

    private let queue = DispatchQueue(label: "jtv.localhls.server")
    private var listener: NWListener?
    private var bodies: [String: (data: Data, refs: Int)] = [:]
    /// Segment-proxy entries (1.22.32): origin URL + the header
    /// set its upstream fetch must carry, refcounted under the
    /// same discipline as `bodies`. Written only by
    /// registerProxy (whose only caller is the vid-snap flatten
    /// in HLSProxy.swift); the playlist store above is never
    /// touched by the proxy path.
    private var proxies: [String: (url: URL, headers: [String: String], refs: Int)] = [:]
    /// Segment witness counters (1.22.32, build-12232/DESIGN.md
    /// §6): the first 8 successful proxy fetches log a served
    /// line, every failure logs with the running total. Queue-
    /// confined like all state here.
    private var segmentServedLogged = 0
    private var segmentFailures = 0
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private var port: UInt16 = 0
    private var startWaiters: [(UInt16?) -> Void] = []

    /// The proxy fetches' session (1.22.32): the HLS loader's
    /// shared-session recipe (HLSProxy.swift) — 15 s per-request
    /// timeout so a dead segment host surfaces inside the
    /// player's stall budget instead of past it.
    private static let proxySession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 15
        config.timeoutIntervalForResource = 120
        return URLSession(configuration: config)
    }()

    /// Stores a playlist body and hands back its loopback URL,
    /// starting the listener first if needed. Nil means the server
    /// is unavailable and the caller should use another rung of
    /// its ladder. (Async since the Swift 6 migration — the old
    /// completion form could not cross queue boundaries cleanly.)
    func register(_ data: Data) async -> URL? {
        guard let port = await start() else { return nil }
        return await withCheckedContinuation { (cont: CheckedContinuation<URL?, Never>) in
            queue.async {
                // Content-addressed name (FNV-1a over the
                // bytes): re-registering the same playlist
                // returns the same URL and adds a reference
                // (see deregister), and different playlists
                // never collide in practice.
                var hash: UInt64 = 1469598103934665603
                for byte in data { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
                let name = "pl-\(hash).m3u8"
                if var entry = self.bodies[name] {
                    entry.refs += 1
                    self.bodies[name] = entry
                } else {
                    self.bodies[name] = (data: data, refs: 1)
                }
                cont.resume(returning: URL(string: "http://127.0.0.1:\(port)/\(name)"))
            }
        }
    }

    /// Stores a segment-proxy entry (origin URL + the header
    /// set its upstream fetch must carry) and hands back its
    /// loopback URL, starting the listener first if needed.
    /// Nothing is fetched or retained at registration time —
    /// the body is fetched per request and never kept (the
    /// loader's segment rule). The name is content-addressed
    /// over the origin URL string (FNV-1a, the register(_:)
    /// discipline): the same segment registered twice — two
    /// variants naming the same file — returns the same URL
    /// and adds a reference. The `seg-` prefix and `.bin`
    /// extension keep the namespace disjoint from the
    /// `pl-….m3u8` playlist names. Nil means the server is
    /// unavailable and the caller should use another rung.
    func registerProxy(url: URL, headers: [String: String]) async -> URL? {
        guard let port = await start() else { return nil }
        return await withCheckedContinuation { (cont: CheckedContinuation<URL?, Never>) in
            queue.async {
                var hash: UInt64 = 1469598103934665603
                for byte in url.absoluteString.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
                let name = "seg-\(hash).bin"
                if var entry = self.proxies[name] {
                    entry.refs += 1
                    self.proxies[name] = entry
                } else {
                    self.proxies[name] = (url: url, headers: headers, refs: 1)
                }
                cont.resume(returning: URL(string: "http://127.0.0.1:\(port)/\(name)"))
            }
        }
    }

    /// Releases one registration taken by register(_:) or
    /// registerProxy(url:headers:): the entry's reference
    /// count drops, and at zero the entry is removed, so a
    /// loopback URL outlives neither its surface nor its
    /// session attempt. An unknown name is a no-op.
    /// Runs on the server's serial queue through the same
    /// continuation shape as register; callers fire-and-forget
    /// from teardown paths.
    func deregister(_ url: URL) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            queue.async {
                let name = url.lastPathComponent
                if var entry = self.bodies[name] {
                    entry.refs -= 1
                    if entry.refs <= 0 {
                        self.bodies[name] = nil
                    } else {
                        self.bodies[name] = entry
                    }
                } else if var entry = self.proxies[name] {
                    entry.refs -= 1
                    if entry.refs <= 0 {
                        self.proxies[name] = nil
                    } else {
                        self.proxies[name] = entry
                    }
                }
                cont.resume()
            }
        }
    }

    private func start() async -> UInt16? {
        await withCheckedContinuation { (cont: CheckedContinuation<UInt16?, Never>) in
            queue.async {
                if self.port != 0 { cont.resume(returning: self.port); return }
                self.startWaiters.append { port in cont.resume(returning: port) }
                guard self.listener == nil else { return }
            do {
                let listener = try NWListener(using: .tcp, on: .any)
                self.listener = listener
                listener.stateUpdateHandler = { [weak self] state in
                    guard let self else { return }
                    switch state {
                    case .ready:
                        self.port = listener.port?.rawValue ?? 0
                        let waiters = self.startWaiters
                        self.startWaiters = []
                        let resolved = self.port != 0 ? self.port : nil
                        waiters.forEach { $0(resolved) }
                    case .failed, .cancelled:
                        self.listener = nil
                        self.port = 0
                        let waiters = self.startWaiters
                        self.startWaiters = []
                        waiters.forEach { $0(nil) }
                    default:
                        break
                    }
                }
                listener.newConnectionHandler = { [weak self] connection in
                    self?.accept(connection)
                }
                listener.start(queue: self.queue)
            } catch {
                let waiters = self.startWaiters
                self.startWaiters = []
                waiters.forEach { $0(nil) }
            }
            }
        }
    }

    private func accept(_ connection: NWConnection) {
        let id = ObjectIdentifier(connection)
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .cancelled, .failed:
                self?.connections[id] = nil
            default:
                break
            }
        }
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if buffer.range(of: Data("\r\n\r\n".utf8)) != nil || isComplete || error != nil {
                self.respond(connection, request: buffer)
            } else {
                self.receive(connection, buffer: buffer)
            }
        }
    }

    private func respond(_ connection: NWConnection, request: Data) {
        let text = String(data: request, encoding: .utf8) ?? ""
        let firstLine = text.components(separatedBy: "\r\n").first ?? ""
        let parts = firstLine.components(separatedBy: " ")
        let path = parts.count >= 2 ? parts[1] : ""
        let name = path.hasPrefix("/") ? String(path.dropFirst()) : path
        if let entry = bodies[name] {
            let data = entry.data
            // Serve witness (L-25 round 3): this server only
            // ever serves playlists — a handful of reads per
            // play — so a success line is a rare event, not
            // per-segment traffic. The ordered serve lines
            // (master, then media) are the device test's proof
            // AVPlayer walked both tiers over loopback.
            DiagLog.log("hls", "phase=loopback outcome=serve bytes=\(data.count)")
            let head = "HTTP/1.1 200 OK\r\nContent-Type: application/vnd.apple.mpegurl\r\nContent-Length: \(data.count)\r\nConnection: close\r\n\r\n"
            connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in })
            connection.send(content: data, completion: .contentProcessed { _ in
                connection.cancel()
            })
        } else if let proxy = proxies[name] {
            serveProxy(connection, url: proxy.url, headers: proxy.headers, requestText: text)
        } else {
            DiagLog.log("hls", "phase=loopback outcome=miss")
            let head = "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }

    // MARK: - Segment proxy serving (1.22.32)

    /// Answers one segment-proxy request: fetches the origin
    /// in full with the STORED headers (never the client's —
    /// AVPlayer's own header set is precisely the shape the
    /// vid-snap o-* tier refuses; build-12231/DESIGN.md §2),
    /// then serves the body from the loopback, slicing it if
    /// the client asked for a Range. Runs on the server
    /// queue; the fetch completion hops back to it before
    /// touching the witness counters or the connection.
    private func serveProxy(_ connection: NWConnection, url: URL,
                            headers: [String: String], requestText: String) {
        var request = URLRequest(url: url)
        for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
        let range = Self.rangeHeader(in: requestText)
        let task = Self.proxySession.dataTask(with: request) { [weak self] data, response, error in
            guard let self else { return }
            self.queue.async {
                self.finishProxy(connection, url: url, range: range,
                                 data: data, response: response, error: error)
            }
        }
        task.resume()
    }

    /// The proxy fetch's verdict + answer, on the server
    /// queue. Witness discipline (build-12232/DESIGN.md §6):
    /// the first 8 successes log a served line, successes
    /// past that are silent (ring volume), EVERY failure
    /// logs with the running failure total — the failure
    /// lines are the stall's signature if the rung still
    /// dies. Statuses, byte counts and error domain#code
    /// only; never a URL or a header value.
    private func finishProxy(_ connection: NWConnection, url: URL, range: String?,
                             data: Data?, response: URLResponse?, error: Error?) {
        if let error {
            segmentFailures += 1
            DiagLog.log("hls", "phase=segment outcome=failed kind=\((error as NSError).domain)#\((error as NSError).code) failures=\(segmentFailures)")
            sendProxyResponse(connection, status: "502 Bad Gateway", contentType: nil, contentRange: nil, body: Data())
            return
        }
        // The verdict order is §6's form-to-condition map:
        // a non-2xx response takes the status= form whether
        // or not a body arrived; bad-response is reserved
        // for a completion with no HTTP response at all, or
        // a 2xx response whose body never arrived — a fetch
        // that yields nothing servable.
        guard let http = response as? HTTPURLResponse else {
            segmentFailures += 1
            DiagLog.log("hls", "phase=segment outcome=failed kind=bad-response failures=\(segmentFailures)")
            sendProxyResponse(connection, status: "502 Bad Gateway", contentType: nil, contentRange: nil, body: Data())
            return
        }
        guard (200..<300).contains(http.statusCode) else {
            segmentFailures += 1
            DiagLog.log("hls", "phase=segment outcome=failed status=\(http.statusCode) failures=\(segmentFailures)")
            sendProxyResponse(connection, status: "502 Bad Gateway", contentType: nil, contentRange: nil, body: Data())
            return
        }
        guard let data else {
            segmentFailures += 1
            DiagLog.log("hls", "phase=segment outcome=failed kind=bad-response failures=\(segmentFailures)")
            sendProxyResponse(connection, status: "502 Bad Gateway", contentType: nil, contentRange: nil, body: Data())
            return
        }
        // The loader's binary hygiene (prepare(), HLSProxy
        // .swift): a PNG-wrapped segment is stripped before
        // AVFoundation sees it, and the body is re-typed
        // honestly by sniffing, never by the origin's name
        // or declared type.
        var body = data
        if HLSProxyLoader.hasPNGMagic(body), let stripped = HLSProxyLoader.stripPNGWrapper(body) {
            body = stripped
        }
        // The served witness fires on the FETCH, before the
        // range below is judged: a 200, a 206 and even a 416
        // answer all rest on the same proven fact — the
        // segment arrived from upstream whole — and §6's
        // rule counts fetches, not answers. bytes is the
        // fetched body — data.count, the pre-strip and
        // pre-slice count — not the slice.
        if segmentServedLogged < 8 {
            segmentServedLogged += 1
            DiagLog.log("hls", "phase=segment outcome=served status=\(http.statusCode) bytes=\(data.count) n=\(segmentServedLogged)")
        }
        let contentType = HLSProxyLoader.sniffContentType(data: body, url: url)
        // Range slicing — the delegate respond() semantics
        // (HLSProxy.swift) applied to a network body: the
        // whole segment was fetched, the slice is cut from
        // it, so a range into the body is byte-exact even
        // after the strip above.
        var status = "200 OK"
        var contentRange: String? = nil
        var slice = body
        if let range, let parsed = Self.parseRange(range, total: body.count) {
            switch parsed {
            case .slice(let r):
                slice = body.subdata(in: r)
                status = "206 Partial Content"
                contentRange = "bytes \(r.lowerBound)-\(r.upperBound - 1)/\(body.count)"
            case .unsatisfiable:
                sendProxyResponse(connection, status: "416 Range Not Satisfiable",
                                  contentType: nil, contentRange: "bytes */\(body.count)", body: Data())
                return
            }
        }
        sendProxyResponse(connection, status: status, contentType: contentType, contentRange: contentRange, body: slice)
    }

    /// Sends one proxy answer and closes the connection —
    /// the playlist branch's send-then-cancel shape.
    private func sendProxyResponse(_ connection: NWConnection, status: String,
                                   contentType: String?, contentRange: String?, body: Data) {
        var head = "HTTP/1.1 \(status)\r\n"
        if let contentType { head += "Content-Type: \(contentType)\r\n" }
        if let contentRange { head += "Content-Range: \(contentRange)\r\n" }
        head += "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8), completion: .contentProcessed { _ in
            if body.isEmpty {
                connection.cancel()
            }
        })
        if !body.isEmpty {
            connection.send(content: body, completion: .contentProcessed { _ in
                connection.cancel()
            })
        }
    }

    /// The client's Range header, if any — the only request
    /// header the proxy reads. The request head ends at the
    /// first empty line.
    private static func rangeHeader(in requestText: String) -> String? {
        for line in requestText.components(separatedBy: "\r\n") {
            if line.isEmpty { break }
            if line.lowercased().hasPrefix("range:") {
                return String(line.dropFirst("range:".count))
                    .trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private enum RangeParse {
        case slice(Range<Int>)
        case unsatisfiable
    }

    /// Parses a single-range `bytes=` spec against the body
    /// length: `bytes=a-b`, `bytes=a-`, `bytes=-n`. Returns
    /// nil for anything else (a multi-range or malformed
    /// spec is ignored — the full body is served, the safe
    /// answer for a shape AVPlayer does not send here).
    private static func parseRange(_ spec: String, total: Int) -> RangeParse? {
        guard spec.hasPrefix("bytes=") else { return nil }
        let parts = String(spec.dropFirst("bytes=".count))
            .trimmingCharacters(in: .whitespaces)
        guard !parts.contains(",") else { return nil }
        let bounds = parts.split(separator: "-", omittingEmptySubsequences: false)
        guard bounds.count == 2 else { return nil }
        let first = bounds[0].trimmingCharacters(in: .whitespaces)
        let second = bounds[1].trimmingCharacters(in: .whitespaces)
        if first.isEmpty {
            // Suffix range: the last n bytes.
            guard let n = Int(second), n > 0 else { return nil }
            guard total > 0 else { return .unsatisfiable }
            return .slice((total - min(n, total))..<total)
        }
        guard let start = Int(first), start >= 0 else { return nil }
        guard start < total else { return .unsatisfiable }
        if second.isEmpty { return .slice(start..<total) }
        guard let end = Int(second), end >= start else { return nil }
        // Clamp BEFORE adding: the end arrives unbounded from
        // the request head (Int.max parses cleanly as an Int)
        // and `end + 1` would trap on arithmetic overflow —
        // the capped-length discipline the delegate respond()
        // in HLSProxy.swift already observes. start < total
        // holds here, so total - 1 >= 0 and clampedEnd + 1
        // cannot overflow.
        let clampedEnd = min(end, total - 1)
        return .slice(start..<(clampedEnd + 1))
    }
}
