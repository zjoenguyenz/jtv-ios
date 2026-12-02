import Foundation
import SwiftUI
import UIKit
import WebKit
import CryptoKit

// MARK: - Networking

enum Net {
    static let defaultUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1"
    static let desktopUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120.0.0.0 Safari/537.36"

    static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 60
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = URLCache(memoryCapacity: 20 * 1024 * 1024, diskCapacity: 100 * 1024 * 1024)
        config.httpMaximumConnectionsPerHost = 12
        return URLSession(configuration: config)
    }()

    static func makeRequest(url: URL, headers: [String: String] = [:], referer: String? = nil) -> URLRequest {
        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        req.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
        if let referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        return req
    }

    /// Cloudflare's JS challenge ("Just a moment…") is served with a
    /// 403/503 (rarely a 200 interstitial). Ordinary Cloudflare pages
    /// also carry challenge-platform scripts, so the body marker alone
    /// is not enough — status or the interstitial title must agree.
    static func isCloudflareChallenge(_ text: String, status: Int) -> Bool {
        let t = text.lowercased()
        if t.contains("<title>just a moment") { return true }
        if status == 403 || status == 503 {
            return t.contains("just a moment")
                || t.contains("challenge-platform")
                || t.contains("challenges.cloudflare.com")
        }
        return false
    }

    /// Marker check for rendered DOM coming back from the WebView
    /// fetcher (no HTTP status available there).
    static func isChallengeHTML(_ text: String) -> Bool {
        let t = text.lowercased()
        return t.contains("<title>just a moment") || t.contains("challenges.cloudflare.com")
    }

    static func fetchText(_ urlString: String, headers: [String: String] = [:]) async throws -> String {
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        // Up to 3 attempts with a short backoff: the VPN tunnel path can
        // drop or garble a first response (-1011), a retry usually lands.
        // v1.22: a hard 4xx (except 429) is NOT retried — the old
        // policy burned ~61 s on failures that could never succeed —
        // and the per-attempt timeout drops to 12 s.
        var lastError: Error = URLError(.unknown)
        var triedWebView = false
        for attempt in 0..<3 {
            var attemptStatus = 0
            do {
                var req = makeRequest(url: url, headers: headers)
                req.timeoutInterval = 12
                let (data, response) = try await session.data(for: req)
                let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                attemptStatus = status
                if isCloudflareChallenge(text, status: status) {
                    // Only a real browser passes this wall. Retrying
                    // URLSession just burns time (the user watched a
                    // 4-minute spinner on SayHentai) — go straight to
                    // the WebView fetcher, once.
                    if !triedWebView {
                        triedWebView = true
                        if let html = await WebFetcher.fetchHTML(url: url),
                           !html.isEmpty, !isChallengeHTML(html) {
                            // v1.22.12: the WebView pass harvests
                            // any clearance cookie into the shared
                            // jar (WebFetcher.harvestCookies), so ONE
                            // plain retry now has a real chance of
                            // returning the RAW body — prefer it when
                            // it does. The WebView body is a DOM
                            // serialization (& → &amp; in attribute
                            // values), which has broken downstream
                            // parsers that match on raw markup
                            // (nhplayer's core-script URL — the
                            // hentaihub device fallback). The
                            // WebView body remains the fallback.
                            if let raw = await cfPlainRetry(url: url, headers: headers) {
                                DiagLog.log("net", "cf-detour host=\(url.host ?? "?") result=raw-retry")
                                return raw
                            }
                            DiagLog.log("net", "cf-detour host=\(url.host ?? "?") result=webview")
                            return html
                        }
                    }
                    throw URLError(.badServerResponse)
                }
                if !(200...299).contains(status) {
                    throw URLError(.badServerResponse)
                }
                // v1.22.13: nhplayer's /player.php answers a plain
                // URLSession fetch with a variant page whose PoW
                // payload never materialises — the real page only
                // exists once its own JS has run in a browser (the
                // 1.22.12 device log showed raw bodies, no
                // cf-detour, and extraction STILL failing). Force
                // this URL through the browser lane even
                // without a Cloudflare classification. NOTE the
                // preference order here is the OPPOSITE of the CF
                // branch above: the gating on this host is keyed
                // to the client, not to cookies — the phone's
                // WebView on the same IP receives the genuine
                // page while its URLSession fetches receive the
                // variant, so a cookie-warmed plain retry would
                // just fetch the variant again (and the variant
                // passes every cfPlainRetry gate). The WebView
                // body is the only body guaranteed to be what a
                // real browser on this device received, and the
                // hentaihub plugin (v1.0.2) was built and proven
                // to extract from its DOM-serialized form. The
                // raw retry survives only as the fallback for a
                // failed WebView pass.
                // Unlike the CF branch, a failed WebView pass here
                // falls back to the ORIGINAL body: that body is
                // what every build up to 1.22.12 returned for this
                // page, so the forced detour can only improve on
                // today's behaviour, never error where today
                // succeeds. The shared triedWebView gate keeps it
                // to one detour per fetchText call across both
                // triggers.
                // v1.22.14: the 1.22.13 device log proved the
                // player step extracts fine from the lane body —
                // the chain then died at the NEXT hop, the core
                // script /player-core-v2.php, which rides this
                // same plain fetcher and is gated the same way
                // (per-resource, client-keyed). The detour now
                // covers both gated resources (see the predicate
                // below). The forced-mode log lines also gain
                // byte counts — returned body vs the original
                // plain body — so a future log can tell a
                // genuine body from a variant shell or an empty
                // one by size alone (host + numbers only, per
                // the DiagLog redaction rules).
                if isNhplayerGatedResource(url), !triedWebView {
                    triedWebView = true
                    if let html = await WebFetcher.fetchHTML(url: url),
                       !html.isEmpty, !isChallengeHTML(html) {
                        DiagLog.log("net", "cf-detour host=\(url.host ?? "?") result=webview bytes=\(html.utf8.count) plain=\(text.utf8.count)")
                        return html
                    }
                    if let raw = await cfPlainRetry(url: url, headers: headers) {
                        DiagLog.log("net", "cf-detour host=\(url.host ?? "?") result=raw-retry bytes=\(raw.utf8.count) plain=\(text.utf8.count)")
                        return raw
                    }
                    DiagLog.log("net", "cf-detour host=\(url.host ?? "?") result=origin bytes=\(text.utf8.count) plain=\(text.utf8.count)")
                    return text
                }
                return text
            } catch {
                // L-16 (1.3.6): the tvOS 1.3.1 per-attempt
                // transport record (L-T17/FL-385), ported —
                // without it the error was reduced to
                // lastError and thrown with no trace, so a
                // refused hop was undiagnosable from the
                // device log (the 123av silent death).
                DiagLog.log("net", "fetchText failed host=\(url.host ?? "?") attempt=\(attempt) status=\(attemptStatus) err=\((error as NSError).domain)#\((error as NSError).code)")
                if (error as? URLError)?.code == .cancelled { throw error }
                lastError = error
                if (400..<500).contains(attemptStatus), attemptStatus != 429 { throw lastError }
                if attempt < 2 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
        }
        throw lastError
    }

    /// The ONE plain retry fetchText is allowed after a WebView
    /// Cloudflare pass (v1.22.12): same request shape as a normal
    /// attempt, no retries of its own, and it never throws — any
    /// failure (transport, non-2xx, or a body that is still a
    /// challenge) returns nil and the caller keeps the WebView
    /// body. Cancellation is not propagated from here on purpose:
    /// the WebView detour it follows is not cancellation-aware
    /// either (fetchHTML completes regardless), so the detour's
    /// semantics stay uniform.
    private static func cfPlainRetry(url: URL, headers: [String: String]) async -> String? {
        var req = makeRequest(url: url, headers: headers)
        req.timeoutInterval = 12
        guard let (data, response) = try? await session.data(for: req) else { return nil }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        guard (200...299).contains(status) else { return nil }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        guard !isCloudflareChallenge(text, status: status), !isChallengeHTML(text) else { return nil }
        return text
    }

    /// The forced-detour targets (v1.22.13, extended
    /// v1.22.14): nhplayer's gated resources — the player page
    /// (/player.php) and its PoW core script
    /// (/player-core-v2.php), the two hops of the hentaihub
    /// chain this host serves as client-keyed variants to a
    /// plain fetcher. The host must be the bare domain or a
    /// subdomain of it, and the path exactly one of the two
    /// (URL.path never carries the query, so ?vid=… / ?t=…&_=…
    /// do not disturb the match).
    private static func isNhplayerGatedResource(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        guard host == "nhplayer.com" || host.hasSuffix(".nhplayer.com") else { return false }
        return url.path == "/player.php" || url.path == "/player-core-v2.php"
    }

    /// vid-snap-player.com family check (1.22.30): the bare
    /// domain or any subdomain of it (the playlist is served
    /// from o-*.vid-snap-player.com after the /v/ redirect).
    static func isVidSnapHost(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return host == "vid-snap-player.com" || host.hasSuffix(".vid-snap-player.com")
    }

    /// The JavSnap token hop (1.22.30): GET
    /// vid-snap-player.com/v/<token>, the one hop of the
    /// javsnap chain that the stack-keyed gate refuses for
    /// URLSession on every UA, every egress, and both
    /// URLSession instances the app uses (FL-612). The
    /// resolve loop detours ONLY this exact shape through a
    /// WebKit load (WebFetcher.fetchVidSnapPlaylist); every
    /// other URL in every chain keeps the legacy fetch.
    static func isVidSnapPlayerHop(_ url: URL) -> Bool {
        isVidSnapHost(url) && url.path.hasPrefix("/v/")
    }

    /// The Origin value the vid-snap playlist tier keys on
    /// (1.22.31, DESIGN build-12231 §2): the scheme + host
    /// of the family's page origin — https://vid-snap-player.com
    /// for any hop URL on the family. Derived, never
    /// hardcoded, so a hop on any family host yields its
    /// own origin. The tier answers 403 without this exact
    /// value on every tier (master, variant, segments) and
    /// 404 for a foreign one — measured by header bisection
    /// from the owner's home egress (d7/d8/d9 probes).
    static func originHeader(for url: URL) -> String? {
        guard isVidSnapHost(url), let scheme = url.scheme, let host = url.host else { return nil }
        return "\(scheme)://\(host)"
    }

    /// The playlist-head test shared by the vid-snap
    /// lane's body classifier and the resolve loop's
    /// acceptance (1.22.31): v1's scalar-trim + #EXTM3U
    /// anchor, factored out so the two can never drift.
    /// The trim set is a strict subset of JavaScript \s
    /// (build-12230/DESIGN.md §3.3), and the test is
    /// scalar-based so a lone CR, a lone LF, and a CRLF
    /// pair all trim.
    static func isPlaylistHead(_ text: String) -> Bool {
        text.drop(while: { $0.unicodeScalars.allSatisfy { " \t\r\n\u{0B}\u{0C}\u{FEFF}\u{00A0}".unicodeScalars.contains($0) } }).hasPrefix("#EXTM3U")
    }

    /// Body classification for the vid-snap lane's witness
    /// line (1.22.31, DESIGN build-12231 §6): the class +
    /// UTF-8 length, never content — playlist (the
    /// #EXTM3U anchor), html (a refusal/challenge page),
    /// empty, or other.
    static func bodyClass(_ body: String) -> String {
        if body.isEmpty { return "empty:0" }
        if isPlaylistHead(body) { return "playlist:\(body.utf8.count)" }
        let head = body.drop(while: { $0.unicodeScalars.allSatisfy { " \t\r\n\u{0B}\u{0C}\u{FEFF}\u{00A0}".unicodeScalars.contains($0) } })
        if head.hasPrefix("<") { return "html:\(body.utf8.count)" }
        return "other:\(body.utf8.count)"
    }

    /// One shaped GET for the vid-snap lane's stage B
    /// (1.22.31): the cfPlainRetry discipline — single
    /// attempt, no retries of its own, never throws — but
    /// unlike cfPlainRetry it reports the HTTP status and
    /// the response's final URL alongside the body,
    /// because stage B's witness needs all three
    /// (DESIGN build-12231 §6). Nil on any transport
    /// error; the caller classifies the outcome itself.
    static func fetchShapedText(url: URL, headers: [String: String]) async -> (status: Int, body: String, finalURL: URL)? {
        var req = makeRequest(url: url, headers: headers)
        req.timeoutInterval = 12
        guard let (data, response) = try? await session.data(for: req),
              let http = response as? HTTPURLResponse else { return nil }
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        return (http.statusCode, text, http.url ?? url)
    }

    /// The relay attempt's outcome for the vid-snap detour
    /// (1.22.33, DESIGN build-12233 §4.2/§6): the terminal
    /// pair when the route produced one (body + the o-*
    /// final URL), the route's HTTP status when it
    /// answered, the elapsed time, and exactly one reason
    /// code per exit. witnessFields renders the §6 fields
    /// — hosts and classes only, never a URL (the relay
    /// base carries a token path and is never logged
    /// anywhere in the app).
    struct VidSnapRelayOutcome {
        let body: String?
        let finalURL: URL?
        let status: Int?
        let reason: String
        let ms: Int

        var witnessFields: String {
            "reason=\(reason) status=\(status.map(String.init) ?? "-") final-host=\(finalURL?.host ?? "-") body=\(body.map(Net.bodyClass) ?? "none") ms=\(ms)"
        }
    }

    /// One GET of the server relay's /vsnap route
    /// (1.22.33): single attempt, 40 s request timeout,
    /// never throws — the fetchShapedText discipline. The
    /// relay performs the /v/ spend and the o-* fetch
    /// server-side (its stack passes the gate the app's
    /// own cannot — build-12233/DESIGN §2) and answers
    /// the lane's terminal pair as JSON. This client
    /// classifies, it does not trust: the returned pair
    /// must pass the same family/playlist tests the
    /// lane's outcome faces before the seam accepts it,
    /// and every exit carries exactly one reason code
    /// (DESIGN §6).
    static func fetchVidSnapRelay(relayBase: String, hopURL: URL, headers: [String: String]) async -> VidSnapRelayOutcome {
        let started = Date()
        func outcome(_ body: String?, _ finalURL: URL?, _ status: Int?, _ reason: String) -> VidSnapRelayOutcome {
            VidSnapRelayOutcome(body: body, finalURL: finalURL, status: status, reason: reason,
                                ms: Int(Date().timeIntervalSince(started) * 1000))
        }
        // The query values are encoded against the RFC 3986
        // unreserved set ONLY — deliberately not URLComponents:
        // it leaves "+" raw in query values, and the relay's
        // parse_qs decodes a raw "+" as a space, which would
        // corrupt any hop URL or Referer carrying one (gate
        // round 1, Lens C). Encoded this way, the relay
        // recovers both values byte-exactly.
        let strict = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let u = hopURL.absoluteString.addingPercentEncoding(withAllowedCharacters: strict),
              let ref = (headers["Referer"] ?? "").addingPercentEncoding(withAllowedCharacters: strict),
              let url = URL(string: relayBase + "/vsnap?u=" + u + "&ref=" + ref) else {
            return outcome(nil, nil, nil, "bad-url")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 40
        let data: Data
        let http: HTTPURLResponse
        do {
            let (d, response) = try await session.data(for: req)
            guard let h = response as? HTTPURLResponse else { return outcome(nil, nil, nil, "transport") }
            data = d
            http = h
        } catch let error as URLError where error.code == .timedOut {
            return outcome(nil, nil, nil, "timeout")
        } catch {
            return outcome(nil, nil, nil, "transport")
        }
        guard http.statusCode == 200 else {
            return outcome(nil, nil, http.statusCode, "http-\(http.statusCode)")
        }
        if let object = try? JSONSerialization.jsonObject(with: data),
           let dict = object as? [String: Any],
           let finalString = dict["finalURL"] as? String,
           let body = dict["body"] as? String,
           let finalURL = URL(string: finalString) {
            guard isVidSnapHost(finalURL), !isVidSnapPlayerHop(finalURL) else {
                return outcome(nil, finalURL, http.statusCode, "bad-final")
            }
            guard isPlaylistHead(body) else {
                return outcome(body, finalURL, http.statusCode, "bad-body")
            }
            return outcome(body, finalURL, http.statusCode, "ok")
        }
        // Not the route's JSON: a step-1 2xx passthrough (the
        // gate answering at the /v/ URL itself, no redirect).
        // If the body is the playlist, name it exactly — the
        // seam still rejects it (the final URL IS the hop),
        // but the witness must not call it JSON corruption
        // (gate round 1, Lens C).
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        if isPlaylistHead(text) {
            return outcome(text, hopURL, http.statusCode, "direct-200")
        }
        return outcome(nil, nil, http.statusCode, "bad-json")
    }

    /// POST variant for plugin hop configs that carry a postBody
    /// (e.g. vlxx's /ajax.php player call). Same retry policy.
    /// Fetch-spec (1.22.25): `contentType` is the RESOLVED MIME
    /// string from MovieService's spec dispatch; nil keeps the
    /// legacy rule bit-for-bit (the headers map's Content-Type
    /// if present, else the form default).
    static func fetchTextPOST(_ urlString: String, body: String, headers: [String: String] = [:], contentType: String? = nil) async throws -> String {
        guard let url = URL(string: urlString) else {
            throw URLError(.badURL)
        }
        var lastError: Error = URLError(.unknown)
        for attempt in 0..<3 {
            var attemptStatus = 0
            do {
                var req = makeRequest(url: url, headers: headers)
                req.httpMethod = "POST"
                req.timeoutInterval = 12
                if let contentType {
                    req.setValue(contentType, forHTTPHeaderField: "Content-Type")
                } else if req.value(forHTTPHeaderField: "Content-Type") == nil {
                    req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                }
                req.httpBody = body.data(using: .utf8)
                let (data, response) = try await session.data(for: req)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                attemptStatus = status
                if !(200...299).contains(status) {
                    throw URLError(.badServerResponse)
                }
                return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            } catch {
                // L-16 (1.3.6): same per-attempt transport
                // record as fetchText (see above).
                DiagLog.log("net", "fetchTextPOST failed host=\(url.host ?? "?") attempt=\(attempt) status=\(attemptStatus) err=\((error as NSError).domain)#\((error as NSError).code)")
                if (error as? URLError)?.code == .cancelled { throw error }
                lastError = error
                if (400..<500).contains(attemptStatus), attemptStatus != 429 { throw lastError }
                if attempt < 2 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
        }
        throw lastError
    }

    static func fetchData(_ urlString: String, headers: [String: String] = [:]) async throws -> Data {
        guard let url = URL(string: urlString) else { throw URLError(.badURL) }
        // v1.22: same retry policy as fetchText (was: zero retries).
        var lastError: Error = URLError(.unknown)
        for attempt in 0..<3 {
            do {
                return try await session.data(for: makeRequest(url: url, headers: headers)).0
            } catch {
                // L-16 (1.3.6): same per-attempt transport
                // record as fetchText (see above).
                DiagLog.log("net", "fetchData failed host=\(url.host ?? "?") attempt=\(attempt) err=\((error as NSError).domain)#\((error as NSError).code)")
                if (error as? URLError)?.code == .cancelled { throw error }
                lastError = error
                if attempt < 2 {
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
        }
        throw lastError
    }
}

// MARK: - WebView fetcher (Cloudflare-challenge fallback)

/// Some sources (SayHentai) sit behind Cloudflare's JavaScript
/// challenge: plain URLSession requests receive a "Just a moment…"
/// page or stall, while a real WebKit view passes the check. This
/// fetcher loads the page in an off-screen WKWebView, lets the
/// challenge solve itself, returns the rendered HTML, and copies the
/// clearance cookies into the shared cookie jar so Net.session can
/// fetch follow-up pages and chapter images directly (the clearance
/// is bound to this device's IP + user agent, both unchanged).
@MainActor
final class WebFetcher: NSObject, WKNavigationDelegate {
    static let shared = WebFetcher()

    /// One browser lane. v1.22: TWO lanes — Cloudflare-walled
    /// fetches (sayhentai list/detail/chapter) used to queue
    /// behind each other through a single webview, so a chapter
    /// open behind a list fetch could wait 10–40 s. Both lanes
    /// share the default website data store, so one lane's
    /// clearance serves the other (and Net.session, via the
    /// harvested cookies).
    private final class Lane {
        var webView: WKWebView?
        var continuation: CheckedContinuation<String?, Never>?
        var dataContinuation: CheckedContinuation<Data?, Never>?
        /// How many extract loops are currently polling for the
        /// lane's in-flight bytes load. One navigation can fire
        /// several didFinish callbacks (challenge → redirect →
        /// real document), each spawning a loop; only the LAST
        /// loop out may deliver a nil verdict, so a slow loop
        /// can't kill a load another loop is about to satisfy.
        var extractorsRunning = 0
        /// Monotonic tag of the lane's current bytes load. Loops
        /// and timeouts act only for the generation that spawned
        /// them, so a loop that outlives a timed-out load cannot
        /// deliver a verdict into the NEXT load on the same lane.
        var dataGeneration = 0
        var extractorsGeneration = 0
        var timeoutTask: Task<Void, Never>?
        var busy = false
    }

    private var lanes: [Lane] = [Lane(), Lane()]

    static func fetchHTML(url: URL) async -> String? {
        await shared.fetch(url: url)
    }

    /// The outcome of one vid-snap hop load (1.22.31,
    /// DESIGN build-12231 §4.2/§6): the playlist body and
    /// the o-* final URL when a stage produced them, plus
    /// the witness fields for EVERY stage that ran. The
    /// v1 lane's bare "rejected" could not separate its
    /// live hypotheses (FL-612), so this struct carries
    /// the separation itself: per-stage status, final
    /// host, and body class, and one reason code naming
    /// the exit.
    struct VidSnapHopOutcome {
        let body: String?
        let finalURL: URL?
        let stage: String
        let aStatus: Int?
        let aFinalHost: String?
        let aBodyClass: String
        let bStatus: Int?
        let bFinalHost: String?
        let bBodyClass: String
        let reason: String

        /// The witness field block for the resolve log
        /// line: hosts and classes only, never URLs or
        /// content (DiagLog redaction law).
        var witnessFields: String {
            "stage=\(stage) a-status=\(aStatus.map { String($0) } ?? "-") a-final-host=\(aFinalHost ?? "-") a-body=\(aBodyClass) b-status=\(bStatus.map { String($0) } ?? "-") b-final-host=\(bFinalHost ?? "-") b-body=\(bBodyClass) reason=\(reason)"
        }
    }

    /// Obtains the vid-snap /v/ hop's playlist with a
    /// player-shaped request instead of a document
    /// navigation (1.22.31, DESIGN build-12231 §3).
    /// Stage A fetch()es the hop URL from the embed
    /// page's own JS context in a WebView — the request
    /// shape the o-* tier's CORS block is built for.
    /// WebKit is expected to present the embed page's
    /// Origin on that fetch (the tier's ACAO echo is the
    /// evidence, DESIGN §3A); whether it does, and
    /// whether the response is readable from the page,
    /// is stage A's device witness, with named exits if
    /// not. Stage B, when A is unavailable or
    /// rejected, learns the o-* URL from a WebView
    /// navigation and fetches it via URLSession with the
    /// hop headers plus that Origin. The load runs on a
    /// dedicated web view created for this load alone
    /// (VidSnapHopLoad), sharing no state with the lanes
    /// above beyond the default website data store's
    /// cookies. Whatever the outcome, the caller applies
    /// its own acceptance test and falls back to its
    /// plain fetch on rejection, so this path can only
    /// ever add a success path.
    static func fetchVidSnapPlaylist(embedPageURL: URL?, hopURL: URL, headers: [String: String] = [:]) async -> VidSnapHopOutcome {
        await VidSnapHopLoad().run(embedPageURL: embedPageURL, hopURL: hopURL, headers: headers)
    }

    /// One clearance task per HOST per session: a rail of twenty
    /// covers behind the same wall shares a single WebView round,
    /// and concurrent callers await the same task rather than
    /// stampeding the lanes.
    private var clearanceTasks: [String: Task<String?, Never>] = [:]

    /// Clears a host's Cloudflare wall once per session by loading
    /// its root in a WebView lane (which also harvests the
    /// clearance cookies into the shared jar).
    static func ensureClearance(for url: URL) async {
        await shared.ensureClearance(url: url)
    }

    private func ensureClearance(url: URL) async {
        guard let host = url.host, !host.isEmpty else { return }
        if let existing = clearanceTasks[host] {
            _ = await existing.value
            return
        }
        var components = URLComponents()
        components.scheme = url.scheme ?? "https"
        components.host = host
        components.path = "/"
        guard let root = components.url else { return }
        let task = Task { @MainActor in await self.fetch(url: root) }
        clearanceTasks[host] = task
        _ = await task.value
    }

    /// Last-resort image bytes: loads the image URL in a WebView
    /// lane (passing any challenge on the way) and reads the image
    /// back out of the rendered document. The caller's headers
    /// (e.g. a Referer a CDN demands) ride along on the load.
    static func fetchImageData(url: URL, headers: [String: String] = [:]) async -> Data? {
        await shared.fetchBytes(url: url, headers: headers)
    }

    private func fetchBytes(url: URL, headers: [String: String]) async -> Data? {
        // v1.22.15 (B-5): lane-wait duration — logged only when
        // the grant needed at least one 200 ms poll wait; a
        // first-try grant logs nothing. No lane behaviour change.
        let enteredAt = Date()
        var waited = false
        while true {
            if let lane = lanes.first(where: { !$0.busy }) {
                lane.busy = true
                if waited {
                    DiagLog.log("lane", "kind=bytes waited_ms=\(Int(Date().timeIntervalSince(enteredAt) * 1000))")
                }
                let data = await loadBytes(url: url, lane: lane, headers: headers)
                lane.busy = false
                return data
            }
            // L-17 (1.3.6): a waiter used to poll forever —
            // uncancellable, no deadline — so a flooded lane
            // starved image loads for an entire session (the
            // 785 s grant in the 2026-11-22 log). A waiter
            // now gives up at ~20 s or on cancellation; the
            // caller lands on the same placeholder it reaches
            // today, minutes sooner.
            if Task.isCancelled { return nil }
            if Date().timeIntervalSince(enteredAt) >= 20 {
                // 1.22.19 (L-17 amendment): a dropped waiter
                // used to leave no trace — the expiry is now
                // on the record with the wait it paid.
                DiagLog.log("lane", "kind=bytes outcome=waiter-expired waited_ms=\(Int(Date().timeIntervalSince(enteredAt) * 1000))")
                return nil
            }
            waited = true
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    private func loadBytes(url: URL, lane: Lane, headers: [String: String]) async -> Data? {
        let wv = ensureWebView(lane: lane)
        return await withCheckedContinuation { (cont: CheckedContinuation<Data?, Never>) in
            lane.dataGeneration += 1
            let generation = lane.dataGeneration
            lane.dataContinuation = cont
            lane.timeoutTask = Task { @MainActor in
                // L-17 (1.3.6): 40 s → 15 s for BYTES loads
                // — the extractor's nil path resolves in
                // ~9.3 s when a navigation completes, so an
                // image navigation unfinished at 15 s is
                // dead and only holds its lane hostage. The
                // HTML load below keeps 40 s (challenge
                // solving legitimately takes longer).
                try? await Task.sleep(nanoseconds: 15_000_000_000)
                self.finishData(lane: lane, nil, generation: generation)
            }
            wv.stopLoading()
            wv.load(Net.makeRequest(url: url, headers: headers))
        }
    }

    private func finishData(lane: Lane, _ data: Data?, generation: Int? = nil) {
        if let generation, generation != lane.dataGeneration { return }
        lane.timeoutTask?.cancel()
        lane.timeoutTask = nil
        lane.dataContinuation?.resume(returning: data)
        lane.dataContinuation = nil
    }

    /// Entry point for a bytes load's didFinish. Several extract
    /// loops may poll for the same load (one per didFinish the
    /// navigation produces); bytes from ANY loop win, and a nil
    /// verdict is delivered only by the last loop out — the load's
    /// own timeout remains the final backstop.
    private func extractImageBytes(lane: Lane, webView: WKWebView, generation: Int) async {
        if lane.extractorsGeneration != generation {
            lane.extractorsGeneration = generation
            lane.extractorsRunning = 0
        }
        lane.extractorsRunning += 1
        let data = await pollForImageBytes(lane: lane, webView: webView, generation: generation)
        guard lane.extractorsGeneration == generation else { return }
        lane.extractorsRunning -= 1
        if let data {
            await self.harvestCookies(from: webView)
            self.finishData(lane: lane, data, generation: generation)
        } else if lane.extractorsRunning == 0 {
            await self.harvestCookies(from: webView)
            self.finishData(lane: lane, nil, generation: generation)
        }
    }

    /// Polls the lane's document until it holds a loaded image
    /// (a challenge page has none), then draws it to a canvas and
    /// returns the PNG bytes. Same-origin image documents are not
    /// canvas-tainted, so the pixels are readable.
    private func pollForImageBytes(lane: Lane, webView: WKWebView, generation: Int) async -> Data? {
        let script = """
        (() => {
          const img = document.images && document.images[0];
          if (!img || !img.complete || img.naturalWidth === 0 || img.naturalHeight === 0) return '';
          if (img.naturalHeight > 6000) return '';
          const c = document.createElement('canvas');
          c.width = img.naturalWidth; c.height = img.naturalHeight;
          c.getContext('2d').drawImage(img, 0, 0);
          return c.toDataURL('image/png');
        })()
        """
        for attempt in 0..<8 {
            try? await Task.sleep(nanoseconds: attempt == 0 ? 900_000_000 : 1_200_000_000)
            if lane.dataContinuation == nil || lane.dataGeneration != generation { return nil }
            let raw = try? await webView.evaluateJavaScript(script)
            guard let dataURL = raw as? String, dataURL.hasPrefix("data:"),
                  let comma = dataURL.firstIndex(of: ",") else { continue }
            let b64 = String(dataURL[dataURL.index(after: comma)...])
            if let data = Data(base64Encoded: b64), !data.isEmpty {
                return data
            }
        }
        return nil
    }

    private func fetch(url: URL) async -> String? {
        // v1.22.15 (B-5): lane-wait duration — logged only when
        // the grant needed at least one 200 ms poll wait; a
        // first-try grant logs nothing. No lane behaviour change.
        let enteredAt = Date()
        var waited = false
        while true {
            if let lane = lanes.first(where: { !$0.busy }) {
                lane.busy = true
                if waited {
                    DiagLog.log("lane", "kind=html waited_ms=\(Int(Date().timeIntervalSince(enteredAt) * 1000))")
                }
                let html = await load(url: url, lane: lane)
                lane.busy = false
                return html
            }
            // L-17 (1.3.6): same waiter deadline +
            // cancellation check as the bytes loop above —
            // the two loops share the lane pool, so an
            // unbounded waiter here starves it identically.
            if Task.isCancelled { return nil }
            if Date().timeIntervalSince(enteredAt) >= 20 {
                // 1.22.19 (L-17 amendment): same expiry
                // record as the bytes loop above.
                DiagLog.log("lane", "kind=html outcome=waiter-expired waited_ms=\(Int(Date().timeIntervalSince(enteredAt) * 1000))")
                return nil
            }
            waited = true
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    private func ensureWebView(lane: Lane) -> WKWebView {
        if let webView = lane.webView { return webView }
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .default()
        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
        wv.customUserAgent = Net.defaultUA
        wv.navigationDelegate = self
        lane.webView = wv
        // Attach invisibly to the key window: WebKit can throttle JS
        // timers in fully detached views, and the challenge is JS.
        if let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .flatMap({ $0.windows })
            .first(where: { $0.isKeyWindow }) {
            wv.isHidden = true
            window.addSubview(wv)
        }
        return wv
    }

    private func lane(for webView: WKWebView) -> Lane? {
        lanes.first(where: { $0.webView === webView })
    }

    private func load(url: URL, lane: Lane) async -> String? {
        let wv = ensureWebView(lane: lane)
        return await withCheckedContinuation { (cont: CheckedContinuation<String?, Never>) in
            lane.continuation = cont
            lane.timeoutTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 40_000_000_000)
                self.finish(lane: lane, nil)
            }
            var req = URLRequest(url: url)
            req.setValue(Net.defaultUA, forHTTPHeaderField: "User-Agent")
            wv.stopLoading()
            wv.load(req)
        }
    }

    private func finish(lane: Lane, _ html: String?) {
        lane.timeoutTask?.cancel()
        lane.timeoutTask = nil
        lane.continuation?.resume(returning: html)
        lane.continuation = nil
    }

    private func harvestCookies(from webView: WKWebView) async {
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        for cookie in cookies {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard let lane = lane(for: webView) else { return }
        Task { @MainActor in
            if lane.dataContinuation != nil {
                await self.extractImageBytes(lane: lane, webView: webView, generation: lane.dataGeneration)
                return
            }
            // The challenge needs a beat to solve and redirect; poll
            // the DOM until it turns into the real page. A
            // cf_clearance cookie means the wall is already passed
            // even if this frame still shows the challenge shell —
            // one short extra beat, then take the DOM as-is.
            for attempt in 0..<6 {
                try? await Task.sleep(nanoseconds: attempt == 0 ? 800_000_000 : 1_200_000_000)
                let raw = try? await webView.evaluateJavaScript("document.documentElement.outerHTML")
                guard let html = raw as? String else { continue }
                if Net.isChallengeHTML(html) {
                    let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
                    if cookies.contains(where: { $0.name == "cf_clearance" }) {
                        try? await Task.sleep(nanoseconds: 600_000_000)
                        let settled = try? await webView.evaluateJavaScript("document.documentElement.outerHTML")
                        if let settledHTML = settled as? String, !Net.isChallengeHTML(settledHTML) {
                            await self.harvestCookies(from: webView)
                            self.finish(lane: lane, settledHTML)
                            return
                        }
                    }
                    continue
                }
                await self.harvestCookies(from: webView)
                self.finish(lane: lane, html)
                return
            }
            let raw = try? await webView.evaluateJavaScript("document.documentElement.outerHTML")
            self.finish(lane: lane, raw as? String)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if let lane = lane(for: webView) { finish(lane: lane, nil); finishData(lane: lane, nil) }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if let lane = lane(for: webView) { finish(lane: lane, nil); finishData(lane: lane, nil) }
    }
}

// MARK: - Vid-snap hop loading (1.22.31)

/// One vid-snap hop load (1.22.31, DESIGN build-12231
/// §4.2): a WKWebView created for this load alone, driven
/// by this object as its navigation delegate, and released
/// when the load finishes. Like the v1 load it replaces,
/// it deliberately does NOT ride WebFetcher's shared
/// lanes: those lanes, their web views, their timeout task
/// and their delegate handlers stay byte-identical to the
/// shipped code, and no navigation of this load can ever
/// reach them (or theirs this one) — the only shared state
/// is the default website data store, whose cookies this
/// load harvests into the shared jar exactly as the lanes
/// do. Where v1 navigated straight to the /v/ URL and read
/// the landed document — which the o-* tier answers with a
/// bare nginx 403, a document navigation being the wrong
/// request shape there (Safari decider, 2026-12-01) — this
/// load asks for the playlist the way the site's own
/// player does:
///
/// - Phase A loads the chain's embed page and fetch()es
///   the hop URL from the page's JS context. WebKit is
///   expected to present the Origin the o-* tier keys
///   on, and the tier's CORS answer (ACAO echoing the
///   embed origin) is the evidence the status, the
///   final URL, and the body will be readable from the
///   page — both are stage A's device witness
///   (DESIGN §3A), not premises.
/// - Phase B (A unavailable or rejected) navigates to the
///   hop URL only to learn the o-* final URL, then
///   fetches that URL via URLSession with the hop headers
///   plus the keyed Origin.
///
/// Every exit is classified into the outcome's witness
/// fields (DESIGN §6) — a bare "rejected" is the failure
/// this design exists to never repeat. The object is
/// retained for the load's duration by its watchdog task
/// and by any poll or fetch task still running.
@MainActor
private final class VidSnapHopLoad: NSObject, WKNavigationDelegate {
    private var webView: WKWebView?
    private var continuation: CheckedContinuation<WebFetcher.VidSnapHopOutcome, Never>?
    private var finished = false
    private var watchdogTask: Task<Void, Never>?
    /// finish()'s bounded-harvest arbitration (gate fix,
    /// round 3): the harvest races a 2 s bound, and both
    /// sides release the same wait through this class
    /// state — no captured locals, all MainActor, resume
    /// exactly once.
    private var harvestWaitContinuation: CheckedContinuation<Void, Never>?
    private var harvestWaitDone = false

    // Load parameters and phase state. Phases: 0 = A page
    // loading, 1 = A fetch in flight, 2 = B revealing,
    // 3 = B fetching, 4 = finished.
    private var embedPageURL: URL?
    private var hopURL: URL?
    private var headers: [String: String] = [:]
    private var phase = 0
    private var startedAt = Date()
    private var phaseBStartedAt = Date()
    /// The identities of this load's own navigations —
    /// the delegate failure callbacks carry no generation,
    /// so this is how a failure is attributed to a phase
    /// (v1's rule, per phase).
    private var embedNavigation: WKNavigation?
    private var revealNavigation: WKNavigation?
    /// Set at the reveal navigation's issuance attempt
    /// (with the phaseBStartedAt re-stamp): the watchdog's
    /// 8 s reveal budget runs from the attempt, so a
    /// nil-returning load still gets its verdict on time
    /// (gate fix, round 2).
    private var revealIssued = false
    private var fetchStarted = false

    // Witness accumulation (DESIGN §6).
    private var stage = "none"
    private var aStatus: Int?
    private var aFinalHost: String?
    private var aBodyClass = "none"
    private var bStatus: Int?
    private var bFinalHost: String?
    private var bBodyClass = "none"
    private var reason = "a-timeout"
    private var playlistBody: String?
    private var playlistFinalURL: URL?

    func run(embedPageURL: URL?, hopURL: URL, headers: [String: String]) async -> WebFetcher.VidSnapHopOutcome {
        await withCheckedContinuation { (cont: CheckedContinuation<WebFetcher.VidSnapHopOutcome, Never>) in
            continuation = cont
            self.embedPageURL = embedPageURL
            self.hopURL = hopURL
            self.headers = headers
            startedAt = Date()
            // Created exactly as WebFetcher creates its
            // lane views (and as the v1 load did): default
            // data store (so the shared cookie jar
            // applies), the app default UA on the view
            // (the requests themselves carry the hop's
            // headers via Net.makeRequest), and attached
            // invisibly to the key window, since WebKit
            // can throttle timers in fully detached views.
            let config = WKWebViewConfiguration()
            config.websiteDataStore = .default()
            let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: config)
            wv.customUserAgent = Net.defaultUA
            wv.navigationDelegate = self
            webView = wv
            if let window = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene })
                .flatMap({ $0.windows })
                .first(where: { $0.isKeyWindow }) {
                wv.isHidden = true
                window.addSubview(wv)
            }
            watchdogTask = Task { @MainActor in await self.watchdog() }
            if let embedPageURL {
                stage = "A"
                phase = 0
                embedNavigation = wv.load(Net.makeRequest(url: embedPageURL, headers: headers))
            } else {
                reason = "a-skipped"
                startPhaseB()
            }
        }
    }

    /// The load's clock (DESIGN §4.2): phase A's 15 s
    /// budget (page load + fetch — on expiry the seed
    /// reason "a-timeout" is already the verdict, and
    /// phase B begins), phase B's 8 s reveal budget, and
    /// a 40 s global backstop that delivers whatever
    /// partial outcome exists rather than hanging the
    /// resolve. Polls every 0.5 s; exits at finish.
    private func watchdog() async {
        while !finished {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if finished { return }
            let now = Date()
            if phase == 0 || phase == 1 {
                if now.timeIntervalSince(startedAt) >= 15 {
                    startPhaseB()
                }
            } else if phase == 2, revealIssued, now.timeIntervalSince(phaseBStartedAt) >= 8 {
                reason = "b-reveal-failed"
                await finish()
                return
            }
            if now.timeIntervalSince(startedAt) >= 40 {
                // The backstop delivers the partial
                // outcome under the reason of the phase it
                // interrupts (gate fix, round 1; DESIGN
                // §4.2/§6): a shaped fetch still in flight
                // is a transport exit, a reveal still in
                // flight a reveal failure. Phases 0/1 keep
                // the seed — a-timeout is the only reason
                // they can hold here, since every specific
                // phase-A exit starts phase B synchronously.
                if phase == 3 {
                    reason = "b-transport"
                } else if phase == 2 {
                    reason = "b-reveal-failed"
                }
                await finish()
                return
            }
        }
    }

    /// Enters phase B exactly once: harvest first (the
    /// shaped fetch should see whatever the embed page
    /// load collected — the lanes' own discipline), then
    /// navigate to the hop URL to learn where it lands.
    private func startPhaseB() {
        guard !finished, phase < 2, let webView, let hopURL else { return }
        phase = 2
        stage = stage == "A" ? "AB" : "B"
        phaseBStartedAt = Date()
        Task { @MainActor in
            await self.harvestCookies(from: webView)
            guard !self.finished, self.phase == 2 else { return }
            // The reveal budget (DESIGN §4.2) runs from
            // the navigation's issuance attempt, not
            // from the harvest: the clock (re)starts and
            // the issuance is marked here, and the
            // watchdog applies the budget from the mark —
            // a nil-returning load included (gate fixes,
            // rounds 1-2).
            self.phaseBStartedAt = Date()
            self.revealIssued = true
            self.revealNavigation = webView.load(Net.makeRequest(url: hopURL, headers: self.headers))
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        if phase == 0, let stored = embedNavigation, navigation === stored {
            // This load's own embed navigation has
            // finished (a server redirect keeps the
            // navigation's identity, so the measured
            // chain lands here): fire the page-context
            // fetch exactly once, from the embed page's
            // own context. A superseding navigation's
            // didFinish is not this phase's to spend —
            // the fetch must run from the embed origin,
            // and a foreign context would both waste the
            // spend and misattribute the witness (gate
            // fix, round 1).
            guard !fetchStarted else { return }
            fetchStarted = true
            phase = 1
            evaluateFetchStarter()
            Task { @MainActor in await self.pollFetchResult() }
        } else if phase == 2, let stored = revealNavigation, navigation === stored {
            // The reveal: only the reveal navigation's
            // OWN didFinish is accepted — provenance, not
            // mere issuance (gate fixes, rounds 2-3). A
            // server redirect keeps the navigation's
            // identity, so the measured chain lands on
            // this very object, and its didFinish precedes
            // any client-side redirect the landing page
            // might spawn. Any other navigation's
            // didFinish in this phase is ignored: before
            // issuance, a late embed didFinish would read
            // webView.url = the embed page — in-family and
            // non-/v/ by construction — and counterfeit
            // the reveal; after issuance, while the reveal
            // is still provisional, webView.url is STILL
            // the embed document's URL, and an
            // embed-spawned navigation finishing in that
            // window would counterfeit the reveal the same
            // way, or kill it early with a premature
            // b-reveal-failed. A reveal that never
            // finishes is the watchdog's verdict (8 s from
            // issuance). The document on the landed URL is
            // the tier's refusal page, irrelevant by
            // design (DESIGN §3B).
            guard let landed = webView.url,
                  Net.isVidSnapHost(landed), !Net.isVidSnapPlayerHop(landed) else {
                reason = "b-reveal-failed"
                Task { @MainActor in await self.finish() }
                return
            }
            phase = 3
            Task { @MainActor in await self.runShapedFetch(revealed: landed) }
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        failNavigation(navigation)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        failNavigation(navigation)
    }

    /// v1's attribution rule, per phase: only this load's
    /// own current navigation may fail its phase. A
    /// redirect-spawned or superseded navigation's failure
    /// leaves the phase to its polls and its budget; an
    /// unknown identity (load returned nil) likewise
    /// defers to the watchdog.
    private func failNavigation(_ navigation: WKNavigation!) {
        if phase == 0 || phase == 1 {
            if let stored = embedNavigation, navigation === stored {
                reason = "a-nav-failed"
                startPhaseB()
            }
        } else if phase == 2, let stored = revealNavigation, navigation === stored {
            reason = "b-reveal-failed"
            Task { @MainActor in await finish() }
        }
    }

    /// Fires the page-context fetch (DESIGN §4.2): the hop
    /// URL enters the script as a JSON string literal
    /// produced by JSONSerialization — never by string
    /// interpolation — and the fetch's outcome lands on a
    /// window key the poll reads back. credentials:
    /// 'include' is the player's own shape: the WebKit
    /// store's cookies ride the fetch.
    private func evaluateFetchStarter() {
        guard let webView, let hopURL,
              let data = try? JSONSerialization.data(withJSONObject: hopURL.absoluteString, options: [.fragmentsAllowed]),
              let literal = String(data: data, encoding: .utf8) else {
            // The starter could not even be built: name
            // it (gate fix, round 1) instead of letting
            // the poll spin to a false a-timeout, and let
            // phase B try.
            reason = "a-start-failed"
            startPhaseB()
            return
        }
        let script = """
        window.__jtvHop = {state: 'pending'};
        fetch(\(literal), {credentials: 'include'})
          .then(function(r) { return r.text().then(function(t) {
            window.__jtvHop = {state: 'done', status: r.status, url: r.url, body: t}; }); })
          .catch(function(e) { window.__jtvHop = {state: 'error', error: String(e)}; });
        """
        // The async overload, like every other
        // evaluateJavaScript call site in this file: the
        // script's completion value is a Promise, which
        // cannot bridge — the call throws that away, and
        // the side effects (the window key, the in-flight
        // fetch) are what the poll reads.
        // The evaluation is side-effecting, so it is
        // guarded BEFORE its await, not after (gate fix,
        // round 3 — the poll and the shaped fetch
        // re-validate after theirs, but a post-await check
        // here could not un-fire a fetch): if this task is
        // scheduled late and the watchdog has already
        // moved the load into phase B, the script must
        // never evaluate in the reveal page's context and
        // spend the token unattributably. Between the
        // guard and the call there is no suspension, so
        // phase B cannot interleave on the MainActor
        // before the evaluation is issued to WebKit.
        Task { @MainActor in
            guard !self.finished, self.phase == 1 else { return }
            _ = try? await webView.evaluateJavaScript(script)
        }
    }

    /// Polls the fetch key every 0.5 s while phase A is in
    /// flight; the phase budget itself is the watchdog's.
    /// A JS exception or an absent key (the page navigated
    /// away mid-fetch, destroying the context) reads as
    /// still-pending — the watchdog's a-timeout is that
    /// exit's verdict.
    private func pollFetchResult() async {
        let probe = "(window.__jtvHop && window.__jtvHop.state !== 'pending') ? JSON.stringify(window.__jtvHop) : ''"
        while !finished, phase == 1 {
            try? await Task.sleep(nanoseconds: 500_000_000)
            if finished || phase != 1 { return }
            guard let webView else { return }
            let raw = try? await webView.evaluateJavaScript(probe)
            // Re-validated after the await (gate fix,
            // round 1): the watchdog may have started
            // phase B while this evaluation was suspended
            // — a result that lands now belongs to a
            // phase that no longer exists, and acting on
            // it would overwrite phase B's reason or tear
            // down its reveal.
            if finished || phase != 1 { return }
            guard let text = raw as? String, !text.isEmpty,
                  let data = text.data(using: .utf8),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
                  let state = obj["state"] as? String else { continue }
            if state == "error" {
                // The promise rejected: the CORS class —
                // WebKit did not make the final response
                // readable from the page (DESIGN §3A's
                // named residual risk).
                reason = "a-fetch-rejected"
                startPhaseB()
                return
            }
            if state == "done" {
                await classifyA(status: obj["status"] as? Int,
                                urlString: obj["url"] as? String,
                                body: obj["body"] as? String)
                return
            }
        }
    }

    /// Records stage A's witness fields and either wins
    /// the lane or hands over to phase B with the reason
    /// named (DESIGN §6's code set, in check order:
    /// status, final URL, body).
    private func classifyA(status: Int?, urlString: String?, body: String?) async {
        let finalURL = urlString.flatMap { URL(string: $0) }
        aStatus = status
        aFinalHost = finalURL?.host
        aBodyClass = Net.bodyClass(body ?? "")
        guard let status, (200...299).contains(status) else {
            reason = "a-bad-status"
            startPhaseB()
            return
        }
        guard let finalURL, Net.isVidSnapHost(finalURL), !Net.isVidSnapPlayerHop(finalURL) else {
            reason = "a-bad-final"
            startPhaseB()
            return
        }
        guard let body, Net.isPlaylistHead(body) else {
            reason = "a-bad-body"
            startPhaseB()
            return
        }
        playlistBody = body
        playlistFinalURL = finalURL
        reason = "ok"
        await finish()
    }

    /// Phase B's fetch (DESIGN §3B): one shaped URLSession
    /// GET of the revealed o-* URL — the hop headers plus
    /// the Origin the tier keys on, derived from the hop
    /// URL. The status comes back with the body, so this
    /// stage's witness is exact.
    private func runShapedFetch(revealed: URL) async {
        guard let hopURL, let origin = Net.originHeader(for: hopURL) else {
            reason = "b-no-origin"
            await finish()
            return
        }
        var shaped = headers
        shaped["Origin"] = origin
        let fetched = await Net.fetchShapedText(url: revealed, headers: shaped)
        // Re-validated after the await (gate fix, round
        // 2 — the poll's round-1 fix, carried to stage
        // B): the backstop may have delivered its own
        // phase-3 verdict while this fetch was in flight;
        // a late result must not overwrite it.
        if finished || phase != 3 { return }
        guard let result = fetched else {
            reason = "b-transport"
            await finish()
            return
        }
        bStatus = result.status
        bFinalHost = result.finalURL.host
        bBodyClass = Net.bodyClass(result.body)
        guard (200...299).contains(result.status) else {
            reason = "b-http-\(result.status)"
            await finish()
            return
        }
        guard Net.isVidSnapHost(result.finalURL), !Net.isVidSnapPlayerHop(result.finalURL) else {
            reason = "b-bad-final"
            await finish()
            return
        }
        guard Net.isPlaylistHead(result.body) else {
            reason = "b-bad-body"
            await finish()
            return
        }
        playlistBody = result.body
        playlistFinalURL = result.finalURL
        reason = "ok"
        await finish()
    }

    /// The load's single exit: harvest, tear down, and
    /// resume exactly once with the accumulated outcome.
    /// The finished flag is set before the first await,
    /// so racing exits (a poll, the watchdog, a delegate
    /// failure) can never resume twice.
    private func finish() async {
        guard !finished else { return }
        finished = true
        phase = 4
        watchdogTask?.cancel()
        watchdogTask = nil
        // The harvest is awaited, but BOUNDED (gate
        // fixes, rounds 2-3): v1 awaited the whole-store
        // harvest here, so whatever this load collected
        // was in the shared jar before the outcome
        // resumed — the ordering the caller's legacy
        // fallback and the next resolve rely on. Round 2
        // made it fire-and-forget so a stuck cookie store
        // could not hold the backstop's exit — but that
        // broke the ordering (the harvest could land
        // mid-chain in another resolve, and the fallback
        // could run cookieless where v1 was primed). The
        // bound restores the ordering in the normal case
        // and keeps the no-hang guarantee: 2 s at most,
        // then the exit proceeds and the harvest lands
        // whenever it lands (a late write to the jar is
        // idempotent). (Stage B's own pre-reveal harvest
        // stays awaited unbounded — the shaped fetch
        // depends on it, and the backstop bounds its
        // stall.)
        if let webView {
            await harvestBounded(from: webView)
        }
        webView?.stopLoading()
        webView?.removeFromSuperview()
        webView = nil
        let outcome = WebFetcher.VidSnapHopOutcome(
            body: playlistBody, finalURL: playlistFinalURL, stage: stage,
            aStatus: aStatus, aFinalHost: aFinalHost, aBodyClass: aBodyClass,
            bStatus: bStatus, bFinalHost: bFinalHost, bBodyClass: bBodyClass,
            reason: reason)
        continuation?.resume(returning: outcome)
        continuation = nil
    }

    /// Races the cookie harvest against a 2 s bound
    /// (gate fix, round 3): whichever side finishes first
    /// releases the wait through the class-state helper,
    /// so the arbitration carries no captured locals and
    /// the continuation resumes exactly once. The losing
    /// side is harmless either way — a late harvest only
    /// writes the shared jar, a late timer finds the wait
    /// already released.
    private func harvestBounded(from webView: WKWebView) async {
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            harvestWaitContinuation = cont
            harvestWaitDone = false
            Task { @MainActor in
                await self.harvestCookies(from: webView)
                self.releaseHarvestWait()
            }
            Task { @MainActor in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                self.releaseHarvestWait()
            }
        }
    }

    private func releaseHarvestWait() {
        guard !harvestWaitDone else { return }
        harvestWaitDone = true
        harvestWaitContinuation?.resume()
        harvestWaitContinuation = nil
    }

    /// Identical to WebFetcher's harvest: cookies the
    /// WebKit stack collected ride the shared jar, so the
    /// lanes and Net.session see them too.
    private func harvestCookies(from webView: WKWebView) async {
        let cookies = await webView.configuration.websiteDataStore.httpCookieStore.allCookies()
        for cookie in cookies {
            HTTPCookieStorage.shared.setCookie(cookie)
        }
    }
}

// MARK: - Image cache

final class ImageCacheManager: @unchecked Sendable {
    static let shared = ImageCacheManager()

    private let cache = NSCache<NSString, UIImage>()
    private var inFlight: [String: Task<UIImage?, Never>] = [:]
    /// Cache keys whose full WebView fallback ladder already
    /// failed this session (see fetchBytesWithFallback).
    private var fallbackFailed: Set<String> = []
    /// L-17 (1.3.6): per-HOST ladder count this session —
    /// the circuit breaker in fetchBytesWithFallback.
    /// Reset by clear(), together with the per-URL memo
    /// above. 1.22.19 (L-17 amendment): the counter counts
    /// ladder ENTRIES, not completed failures — see the
    /// breaker site in fetchBytesWithFallback.
    private var hostLadderEntries: [String: Int] = [:]
    /// I-5 (AUDIT-IOS): prefetch pending queue + active count,
    /// guarded by `lock` like inFlight. At most
    /// `prefetchWorkers` prefetch loads run at once (the tvOS
    /// bound); visible-card loads via loadImage are not counted.
    private var prefetchQueue: [(urlString: String, headers: [String: String], key: String)] = []
    private var prefetchActive = 0
    private static let prefetchWorkers = 3
    private let lock = NSLock()
    /// v1.22 disk tier (~300 MB, LRU by modification date): every
    /// cold launch used to re-download every poster — the memory
    /// cache alone could not survive a relaunch.
    private let diskDir: URL
    private let diskCap = 300 * 1024 * 1024

    private init() {
        cache.countLimit = 400
        cache.totalCostLimit = 256 * 1024 * 1024
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        diskDir = caches.appendingPathComponent("jtv-images", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)
        let dir = diskDir, cap = diskCap
        Task.detached { Self.pruneDisk(dir: dir, cap: cap) }
    }

    private func diskURL(for key: String) -> URL {
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return diskDir.appendingPathComponent(digest)
    }

    private static func pruneDisk(dir: URL, cap: Int) {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else { return }
        var total = 0
        var sized: [(url: URL, size: Int, date: Date)] = []
        for entry in entries {
            let values = try? entry.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = values?.fileSize ?? 0
            total += size
            sized.append((entry, size, values?.contentModificationDate ?? .distantPast))
        }
        guard total > cap else { return }
        for entry in sized.sorted(by: { $0.date < $1.date }) {
            if total <= cap { break }
            try? fm.removeItem(at: entry.url)
            total -= entry.size
        }
    }

    /// Real memory cost of a decoded bitmap. The old accounting
    /// used the COMPRESSED byte count, so the 256 MB cap was
    /// fictitious — decoded posters run 5–15× their file size.
    private func decodedCost(_ image: UIImage) -> Int {
        Int(image.size.width * image.size.height * image.scale * image.scale * 4)
    }

    /// Caps pathological decodes (4K backdrops) at a 2048 px long
    /// edge; normal posters and manga pages pass through untouched.
    /// A reading page or strip is NEVER capped: its short edge is
    /// the reading width (a SayHentai strip runs ~720 x 10000), and
    /// capping the long edge crushed one to ~147 px wide — the
    /// owner-reported "very blurry" pages of 2026-11-18, which the
    /// plugin's HD files never caused. Only an image large in BOTH
    /// dimensions (a backdrop, a photo) is capped. The disk tier
    /// stores the original bytes, so this fix also heals chapters
    /// already cached on the device.
    private func capped(_ image: UIImage) -> UIImage {
        let pixelW = image.size.width * image.scale
        let pixelH = image.size.height * image.scale
        let longest = max(pixelW, pixelH)
        guard longest > 2048 else { return image }
        guard min(pixelW, pixelH) > 1080 else { return image }
        let ratio = 2048 / longest
        let target = CGSize(width: pixelW * ratio, height: pixelH * ratio)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private func key(for url: String, headers: [String: String]) -> String {
        if headers.isEmpty { return url }
        let suffix = headers.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
        return url + "|" + suffix
    }

    func cachedImage(for urlString: String, headers: [String: String] = [:]) -> UIImage? {
        cache.object(forKey: key(for: urlString, headers: headers) as NSString)
    }

    func loadImage(urlString: String, headers: [String: String] = [:]) async -> UIImage? {
        let k = key(for: urlString, headers: headers)
        if let hit = cache.object(forKey: k as NSString) { return hit }
        guard let url = URL(string: urlString) else { return nil }

        // Swift 6: NSLock.lock()/unlock() are unavailable in
        // async contexts; scoped withLock is the sanctioned
        // form. The check-and-set MUST stay inside ONE critical
        // section — the pre-migration code held the lock across
        // the check, the Task creation and the registration,
        // and splitting that into two sections (an earlier
        // conversion did) loses the dedupe guarantee: two
        // concurrent calls could both miss the check and both
        // fetch, and a finishing task's cleanup could clear a
        // successor's registration. So the task is created AND
        // registered inside a single withLock section that
        // returns it; the section itself never awaits.
        let task: Task<UIImage?, Never> = lock.withLock {
            if let existing = inFlight[k] { return existing }
            let created = Task<UIImage?, Never> {
                defer {
                    self.lock.withLock { self.inFlight[k] = nil }
                }
                // Disk tier first: decode + promote to memory.
                let disk = self.diskURL(for: k)
                if let data = try? Data(contentsOf: disk), let image = UIImage(data: data) {
                    let cappedImage = self.capped(image)
                    self.cache.setObject(cappedImage, forKey: k as NSString, cost: self.decodedCost(cappedImage))
                    return cappedImage
                }
                guard let data = await self.fetchBytesWithFallback(url: url, headers: headers, cacheKey: k),
                      let image = UIImage(data: data) else { return nil }
                try? data.write(to: disk, options: .atomic)
                let cappedImage = self.capped(image)
                self.cache.setObject(cappedImage, forKey: k as NSString, cost: self.decodedCost(cappedImage))
                return cappedImage
            }
            inFlight[k] = created
            return created
        }
        return await task.value
    }

    /// Direct fetch first — the overwhelming majority of hosts
    /// answer it and nothing changes for them. Hosts behind a
    /// Cloudflare wall refuse the plain request even though the
    /// same app's TEXT fetches get through (they have a WebView
    /// fallback; image loads never did — SayHentai covers sat
    /// behind the wall while its lists loaded fine). Only a
    /// wall-shaped failure (401/403/503 or a challenge body)
    /// escalates: clear the host's wall once via the WebView,
    /// retry direct (clearance cookies are in the shared jar by
    /// then, and the user agent matches the WebView's), and as a
    /// last resort pull the bytes out of the WebView itself.
    /// Ordinary failures (404, dead host, timeout) fail exactly
    /// as before and never touch the WebView lanes; a URL whose
    /// whole ladder failed is remembered for the session so
    /// re-scrolling a dead rail doesn't re-pay it.
    private func fetchBytesWithFallback(url: URL, headers: [String: String], cacheKey: String) async -> Data? {
        // Some hosts (sayhentai.cx's /storage/ covers, measured
        // 2026-11-18) refuse image requests that arrive with no
        // Referer at all — Cloudflare serves its hard block page
        // even to Safari on a direct image navigation, while the
        // same image loads fine inside the site's own pages. A
        // browser loading an image embedded in a page sends that
        // page as the Referer; with no caller-supplied Referer,
        // send the image host's own root — the closest equivalent
        // (the site's pages are the only referrers these images
        // ever legitimately have). Callers that pass an explicit
        // Referer (the manga reader) keep theirs.
        var hdrs = headers
        if !hdrs.keys.contains(where: { $0.lowercased() == "referer" }), let host = url.host, !host.isEmpty {
            hdrs["Referer"] = "\(url.scheme ?? "https")://\(host)/"
        }
        func direct() async -> (data: Data?, wall: Bool) {
            var req = Net.makeRequest(url: url, headers: hdrs)
            req.timeoutInterval = 30
            guard let (data, response) = try? await Net.session.data(for: req) else { return (nil, false) }
            if UIImage(data: data) != nil { return (data, false) }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 401 || status == 403 || status == 503 { return (nil, true) }
            let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
            return (nil, Net.isCloudflareChallenge(text, status: status))
        }
        let first = await direct()
        if let data = first.data { return data }
        guard first.wall else { return nil }
        if lock.withLock({ fallbackFailed.contains(cacheKey) }) { return nil }
        // L-17 (1.3.6): per-host circuit breaker. The per-URL
        // memo above cannot stop a wall-refusing host with
        // endless unique URLs (fourhoi.com, MissAV's image
        // CDN): every poster paid a clearance + lane burn and
        // the 2 WebView lanes drowned for a whole session
        // (2026-11-22 log — lane waits climbed to 785 s).
        // After 3 this session the host fails right here:
        // the direct attempt above still runs (a recovered
        // host serves again immediately), but no clearance
        // and no lane are spent on it.
        // 1.22.19 (L-17 amendment): the count is taken at
        // ladder ENTRY, not at ladder completion. The
        // 1.22.18 log showed why completion counting fails:
        // prefetch fires up to 60 loads at once, so bursts
        // of ×8/×19 simultaneous fourhoi loads ALL passed
        // this check while the counter still read 0 — the
        // first completed failure only landed ~15-40 s
        // later. Counting the entry (here, before any
        // clearance or lane is spent) trips the breaker
        // after 3 entries even mid-burst. A host whose
        // ladder WORKS is unaffected in practice: once
        // clearance lands, direct attempts succeed and
        // the ladder is never entered again.
        if let host = url.host, !host.isEmpty {
            let entered = lock.withLock { () -> Bool in
                if (hostLadderEntries[host] ?? 0) >= 3 { return false }
                hostLadderEntries[host, default: 0] += 1
                return true
            }
            guard entered else { return nil }
        }
        await WebFetcher.ensureClearance(for: url)
        if let data = (await direct()).data { return data }
        if let data = await WebFetcher.fetchImageData(url: url, headers: hdrs) { return data }
        // The whole ladder failed: log the HOST only (DiagLog
        // law — never the signed/full URL) so a dead image host
        // is diagnosable from the exported log.
        DiagLog.log("image", "fallback ladder failed host=\(url.host ?? "?")")
        // The per-URL memo is the only completion-side
        // record now — the host's breaker count was
        // already taken at ladder entry (1.22.19).
        lock.withLock {
            _ = fallbackFailed.insert(cacheKey)
        }
        return nil
    }

    /// Warms memory/disk for images about to be scrolled into
    /// (rails after a section lands, the manga reader's next
    /// pages). Deduped against the cache and in-flight loads.
    func prefetch(urlStrings: [String], headers: [String: String] = [:]) {
        // I-5 (AUDIT-IOS): the same URLs as before (first 60 of
        // each call, already-cached ones skipped) now go through
        // a pending queue drained by at most `prefetchWorkers`
        // concurrent loads — the BOUND ported from the tvOS
        // ImageCacheManager. Unlike tvOS, a new call does NOT
        // replace the queue: nothing a caller asked for is
        // dropped. The new batch goes to the FRONT (in its own
        // order) so the latest caller — e.g. the manga reader's
        // next pages — is not stuck behind older Home rails.
        lock.withLock {
            var batch: [(urlString: String, headers: [String: String], key: String)] = []
            var batchKeys = Set<String>()
            for urlString in urlStrings.prefix(60) {
                let k = key(for: urlString, headers: headers)
                if cache.object(forKey: k as NSString) != nil { continue }
                if !batchKeys.insert(k).inserted { continue }
                batch.append((urlString, headers, k))
            }
            guard !batch.isEmpty else { return }
            prefetchQueue.removeAll { batchKeys.contains($0.key) }
            prefetchQueue.insert(contentsOf: batch, at: 0)
        }
        pumpPrefetch()
    }

    /// I-5: claims pending items under the lock (never awaiting
    /// while holding it) and starts their loads; each finished
    /// load frees its slot and re-pumps. Entries that became
    /// cached or in flight (e.g. a visible card started them)
    /// since enqueue are dropped without consuming a slot —
    /// loadImage's own in-flight dedupe would have joined them.
    private func pumpPrefetch() {
        while true {
            let item: (urlString: String, headers: [String: String], key: String)? = lock.withLock {
                while prefetchActive < Self.prefetchWorkers, !prefetchQueue.isEmpty {
                    let next = prefetchQueue.removeFirst()
                    if cache.object(forKey: next.key as NSString) != nil { continue }
                    if inFlight[next.key] != nil { continue }
                    prefetchActive += 1
                    return next
                }
                return nil
            }
            guard let item else { return }
            Task {
                _ = await self.loadImage(urlString: item.urlString, headers: item.headers)
                self.lock.withLock { self.prefetchActive -= 1 }
                self.pumpPrefetch()
            }
        }
    }

    func clear() {
        cache.removeAllObjects()
        // v1.22.15 (F-2): the Settings action ("Xoá bộ nhớ đệm
        // ảnh") now tells the truth — it also empties the disk
        // tier and resets the session failure memo, not just
        // the memory tier. Synchronous on purpose: clear() is
        // an explicit user action and the disk directory is
        // empty when it returns.
        if let entries = try? FileManager.default.contentsOfDirectory(at: diskDir, includingPropertiesForKeys: nil) {
            for entry in entries {
                try? FileManager.default.removeItem(at: entry)
            }
        }
        lock.withLock {
            fallbackFailed.removeAll()
            hostLadderEntries.removeAll()
        }
    }
}

/// Async image view backed by ImageCacheManager (supports custom headers,
/// e.g. the Referer manga CDNs require).
struct CachedAsyncImage: View {
    let urlString: String
    var headers: [String: String] = [:]
    var contentMode: ContentMode = .fill

    @State private var image: UIImage?
    @State private var failed = false

    /// v1.22.15 (F-1): the task identity MUST match
    /// ImageCacheManager.key(for:headers:) — the URL alone
    /// when headers is empty, else the URL + "|" + the
    /// headers sorted by key as "k=v" joined by "&" — so the
    /// view reloads exactly when the manager's cache entry
    /// would differ (a same-URL/different-headers request is
    /// a different image to the manager, and now to the view).
    private var identity: String {
        if headers.isEmpty { return urlString }
        let suffix = headers.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "&")
        return urlString + "|" + suffix
    }

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
            } else if failed {
                Rectangle()
                    .fill(Color.white.opacity(0.05))
                    .overlay {
                        Image(systemName: "photo")
                            .foregroundStyle(.white.opacity(0.25))
                    }
            } else {
                Rectangle()
                    .fill(Color.white.opacity(0.05))
                    .overlay { ProgressView().tint(.white.opacity(0.5)) }
            }
        }
        .task(id: identity) {
            image = nil
            failed = false
            if let cached = ImageCacheManager.shared.cachedImage(for: urlString, headers: headers) {
                image = cached
                return
            }
            let loaded = await ImageCacheManager.shared.loadImage(urlString: urlString, headers: headers)
            if let loaded { image = loaded } else { failed = true }
        }
    }
}

// MARK: - Haptics

enum Haptics {
    static func tap() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func select() {
        UISelectionFeedbackGenerator().selectionChanged()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}
