import CryptoKit
import Foundation

/// Pure, platform-free link logic — a 1:1 port of `sdk-react-native/src/core.ts`.
/// `Tests/StraitSDKTests/conformance-vectors.json` is the cross-language
/// contract (see shared-spec/SDK-CONTRACT.md).

/// How the app received a link.
public enum LinkRoute: String, Equatable, Decodable {
    case appLink = "app_link"
    case customScheme = "custom_scheme"
    case installReferrer = "install_referrer"
    case fingerprint
    /// A deferred link claimed from the clipboard boost's handoff link (B19).
    case clipboard
    /// The app opened from a push notification that carried the link (`StraitLinks.handlePushOpen`, B32).
    case push
}

/// What the app was doing when the link arrived.
public enum AppStateAtLink: String, Equatable, Decodable {
    case closed, background, foreground
}

/// App lifecycle state, as `AppStateTracker` sees it.
public enum AppLifecycleState: String, Equatable, Decodable {
    case active, background, inactive
}

/// Screen width as a browser reports it (`screen.width`). Chrome rounds
/// fractional logical widths UP (1080 px at 2.625 = 411.43 → 412). Matching
/// needs the app and the browser at the tap to agree.
func browserScreenWidth(_ logicalWidth: Double) -> Int {
    Int((logicalWidth - 0.001).rounded(.up))
}

/// The `screenWidth` device field (B17): the screen's SHORTER side, as a browser
/// reports it. Safari's `screen.width` at the tap is the portrait width whatever
/// the orientation, so an app first launched in landscape (844×390) still reports 390.
public func portraitScreenWidth(_ logicalWidth: Double, _ logicalHeight: Double) -> Int {
    browserScreenWidth(min(logicalWidth, logicalHeight))
}

struct SplitUrl: Equatable, Decodable {
    let scheme: String
    let host: String
    let path: String
    let params: [String: String]
}

private let urlPattern = try! NSRegularExpression(
    pattern: "^([a-z][a-z0-9+.-]*)://([^/?#]*)([^?#]*)(?:\\?([^#]*))?",
    options: [.caseInsensitive]
)
private let schemePrefix = try! NSRegularExpression(pattern: "^[a-z][a-z0-9+.-]*://", options: [.caseInsensitive])

/// Split a URL without relying on platform URL classes (`URLComponents`
/// treats '+' and malformed input differently from the other SDKs). Scheme
/// and host are lower-cased; '+' and %-escapes in the query are decoded;
/// fragment dropped.
func splitUrl(_ u: String) -> SplitUrl? {
    let s = u.trimmingCharacters(in: .whitespacesAndNewlines) as NSString
    guard let m = urlPattern.firstMatch(in: s as String, range: NSRange(location: 0, length: s.length)) else {
        return nil
    }
    func group(_ i: Int) -> String? {
        let r = m.range(at: i)
        return r.location == NSNotFound ? nil : s.substring(with: r)
    }
    var params: [String: String] = [:]
    for pair in (group(4) ?? "").components(separatedBy: "&") where !pair.isEmpty {
        if let eq = pair.range(of: "=") {
            params[decode(String(pair[..<eq.lowerBound]))] = decode(String(pair[eq.upperBound...]))
        } else {
            params[decode(pair)] = ""
        }
    }
    let path = group(3) ?? ""
    return SplitUrl(
        scheme: (group(1) ?? "").lowercased(),
        host: (group(2) ?? "").lowercased(),
        path: path.isEmpty ? "/" : path,
        params: params
    )
}

/// JS `decodeURIComponent(s.replace(/\+/g, ' '))`, returning `s` unchanged
/// when it has a malformed escape (as the JS `catch` does).
func decode(_ s: String) -> String {
    s.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? s
}

// normalizeLinkHosts runs in StraitLinks.init, on the main thread at app launch. The first
// NSRegularExpression in a process loads ICU (~0.6 ms), so these two checks are plain ASCII scans
// with the same rules as the regexes they replace (and the JS reference's ASCII \\d) (H3).
private func isAsciiLetter(_ b: UInt8) -> Bool { (b | 0x20) >= 0x61 && (b | 0x20) <= 0x7A }
private func isAsciiDigit(_ b: UInt8) -> Bool { b >= 0x30 && b <= 0x39 }

/// `splitUrl(u)?.host`: the lower-cased host of `scheme://host…`, or nil when `u` has no scheme.
private func schemeHost(_ u: String) -> String? {
    let b = Array(u.utf8)
    guard let first = b.first, isAsciiLetter(first) else { return nil }
    var i = 1
    while i < b.count, isAsciiLetter(b[i]) || isAsciiDigit(b[i]) || b[i] == 0x2B || b[i] == 0x2E || b[i] == 0x2D { i += 1 }
    guard b[i...].starts(with: [0x3A, 0x2F, 0x2F]) else { return nil } // "://"
    let host = b[(i + 3)...].prefix { $0 != 0x2F && $0 != 0x3F && $0 != 0x23 } // up to / ? #
    return String(decoding: host, as: UTF8.self).lowercased()
}

/// `^[a-z0-9.-]+(:\\d+)?$`, case-insensitive.
private func isBareHost(_ t: String) -> Bool {
    let b = Array(t.utf8)
    var i = 0
    while i < b.count, isAsciiLetter(b[i]) || isAsciiDigit(b[i]) || b[i] == 0x2E || b[i] == 0x2D { i += 1 }
    if i == 0 { return false }
    if i == b.count { return true }
    return b[i] == 0x3A && i + 1 < b.count && b[(i + 1)...].allSatisfy(isAsciiDigit)
}

/// The hosts that serve Strait short links: the endpoint's host plus each of
/// `linkHosts`, given as URLs (`https://go.brand.com`) or bare hosts
/// (`go.brand.com`, `localhost:3000`). Lower-cased, de-duplicated in order;
/// blanks and anything with a path or spaces are ignored.
func normalizeLinkHosts(_ endpoint: String, _ linkHosts: [String] = []) -> [String] {
    var out: [String] = []
    for h in [endpoint] + linkHosts {
        let t = h.trimmingCharacters(in: .whitespacesAndNewlines)
        let host = schemeHost(t) ?? (isBareHost(t) ? t.lowercased() : nil)
        if let host = host, !host.isEmpty, !out.contains(host) { out.append(host) }
    }
    return out
}

/// The `strait_link` id inside a Play Install Referrer string, or nil.
func parseStraitLink(_ referrer: String?) -> String? {
    referrerParam(referrer, "strait_link")
}

/// The tap id (`strait_click`) inside a Play Install Referrer string, or nil.
/// Joins the install to the exact tap that sent the user to the store.
func parseStraitClick(_ referrer: String?) -> String? {
    guard let v = referrerParam(referrer, "strait_click"), isClickId(v) else { return nil }
    return v
}

private func referrerParam(_ referrer: String?, _ key: String) -> String? {
    guard let referrer = referrer, !referrer.isEmpty else { return nil }
    for pair in referrer.components(separatedBy: "&") {
        guard let eq = pair.range(of: "="), pair[..<eq.lowerBound] == key else { continue }
        let v = decode(String(pair[eq.upperBound...]))
        return v.isEmpty ? nil : v
    }
    return nil
}

/// A tap id as Strait issues it (uuid); anything else is ignored.
private let clickIdPattern = try! NSRegularExpression(
    pattern: "^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\\z", options: [.caseInsensitive]
)

private func isClickId(_ v: String) -> Bool {
    clickIdPattern.firstMatch(in: v, range: NSRange(location: 0, length: (v as NSString).length)) != nil
}

/// A URL with its `strait_click` tap id taken out (`takeClickId`).
struct ClickIdSplit: Equatable {
    let url: String
    /// The tap id, lower-cased; nil when absent or malformed.
    let clickId: String?
}

/// Remove every `strait_click` parameter from a URL's query, keeping the rest
/// of the URL byte-for-byte (fragment included). Returns the cleaned URL and
/// the tap id (nil when absent or malformed). The app never sees the tap id.
func takeClickId(_ raw: String) -> ClickIdSplit {
    let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
    let hash = s.firstIndex(of: "#")
    let beforeHash = hash.map { String(s[..<$0]) } ?? s
    let frag = hash.map { String(s[$0...]) } ?? ""
    guard let q = beforeHash.firstIndex(of: "?") else { return ClickIdSplit(url: s, clickId: nil) }
    var clickId: String?
    let kept = beforeHash[beforeHash.index(after: q)...].components(separatedBy: "&").filter { pair in
        let eq = pair.range(of: "=")
        let key = eq.map { String(pair[..<$0.lowerBound]) } ?? pair
        if decode(key) != "strait_click" { return true }
        let v = decode(eq.map { String(pair[$0.upperBound...]) } ?? "")
        if isClickId(v) { clickId = v.lowercased() }
        return false
    }
    let query = kept.joined(separator: "&")
    return ClickIdSplit(url: String(beforeHash[..<q]) + (query.isEmpty ? "" : "?" + query) + frag, clickId: clickId)
}

/// What a URL handed to the app means.
enum ClassifiedUrl: Equatable {
    /// https on a Strait link host → a short link; ask /v1/resolve (route `app_link`).
    case shortLink
    /// The URL already carries the destination. `clickId` is the tap id from a
    /// Strait hand-off (removed from url/params), else nil.
    case destination(route: LinkRoute, url: String, path: String, params: [String: String], clickId: String?)
}

/// The deep link inside an old Firebase Dynamic Links long link (contract B22):
/// `https://<x>.page.link/?link=<url>&apn=…` → `<url>`. Only on a `*.page.link`
/// host, only at the root path, only when `link` is an absolute http(s) URL with
/// a host. Anything else → nil (a page.link short link is resolved by the engine).
func pageLinkLongLink(_ p: SplitUrl) -> String? {
    guard p.host.hasSuffix(".page.link"), p.path == "/" || p.path.isEmpty else { return nil }
    guard let link = p.params["link"], !link.isEmpty, let inner = splitUrl(link),
          inner.scheme == "https" || inner.scheme == "http", !inner.host.isEmpty else { return nil }
    return link.trimmingCharacters(in: .whitespacesAndNewlines)
}

/// - https on a Strait link host → `.shortLink`. Except an FDL long link on a
///   `*.page.link` link host (B22): its `link=` value IS the destination, read on
///   the device with no network call.
/// - other https (a verified link on the customer's own site) → it IS the destination.
/// - yourapp://host/path (browser hand-off) → destination https://host/path.
/// A `strait_click` tap id is removed from the destination and returned apart.
/// Returns nil for anything that isn't a URL.
func classifyUrl(_ raw: String, linkHosts: [String]) -> ClassifiedUrl? {
    guard let p0 = splitUrl(raw) else { return nil }
    let isWeb = p0.scheme == "https" || p0.scheme == "http"
    if isWeb && linkHosts.map({ $0.lowercased() }).contains(p0.host) {
        if let long = pageLinkLongLink(p0),
           case let .destination(_, url, path, params, clickId)? = classifyUrl(long, linkHosts: []) {
            return .destination(route: .appLink, url: url, path: path, params: params, clickId: clickId)
        }
        return .shortLink
    }
    let taken = takeClickId(raw)
    let clean = taken.url
    guard let p = splitUrl(clean) else { return nil }
    let url = isWeb ? clean : schemePrefix.stringByReplacingMatches(
        in: clean, range: NSRange(location: 0, length: (clean as NSString).length), withTemplate: "https://"
    )
    return .destination(route: isWeb ? .appLink : .customScheme, url: url, path: p.path, params: p.params, clickId: taken.clickId)
}

/// Open reports waiting to be sent are kept at most this long (ms)…
let OPEN_QUEUE_MAX_AGE_MS: Double = 7 * 24 * 60 * 60 * 1000
/// …and at most this many (oldest dropped first).
let OPEN_QUEUE_MAX = 100

/// Prune a pending-report queue: drop reports older than `OPEN_QUEUE_MAX_AGE_MS`
/// (by their `at`), then keep the newest `OPEN_QUEUE_MAX`. Order is kept.
func pruneOpenQueue<T>(_ queue: [T], now: Double, at: (T) -> Double) -> [T] {
    Array(queue.filter { now - at($0) <= OPEN_QUEUE_MAX_AGE_MS }.suffix(OPEN_QUEUE_MAX))
}

/// Conversion events carry the tap id of the most recent attributed link open
/// for this long, ms (contract B15).
let ATTRIBUTION_WINDOW_MS: Double = 7 * 24 * 60 * 60 * 1000

/// Storage value for the remembered tap (key `strait.lastTap`):
/// `{"clickId":…,"at":<epoch ms>}`.
func rememberTap(_ clickId: String, at: Double) -> String {
    let obj: [String: Any] = ["clickId": clickId.lowercased(), "at": Int64(at)]
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
          let s = String(data: data, encoding: .utf8) else { return "" }
    return s
}

/// The `clickId` a conversion event sends (contract B15): a non-empty
/// `explicit` wins; otherwise the remembered tap (`stored`, see `rememberTap`)
/// when it is a valid tap id opened at most `ATTRIBUTION_WINDOW_MS` before
/// `now` (and not after it). Anything unreadable means no tap.
func eventClickId(_ stored: String?, now: Double, explicit: String? = nil) -> String? {
    if let explicit = explicit, !explicit.isEmpty { return explicit }
    guard let stored = stored, !stored.isEmpty, let data = stored.data(using: .utf8),
          let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let clickId = obj["clickId"] as? String, isClickId(clickId),
          let atNum = obj["at"] as? NSNumber, CFGetTypeID(atNum) != CFBooleanGetTypeID()
    else { return nil }
    let at = atNum.doubleValue
    guard at.isFinite else { return nil }
    let age = now - at
    return age >= 0 && age <= ATTRIBUTION_WINDOW_MS ? clickId.lowercased() : nil
}

/// B28: the days after the install that send a "came back" note, and a day in ms.
let RETURN_DAYS = [1, 7, 30]
let DAY_MS: Double = 24 * 60 * 60 * 1000

/// A JSON number (not a bool, which JSONSerialization also bridges to NSNumber).
func jsonNumber(_ v: Any?) -> Double? {
    guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
    return n.doubleValue
}

/// Storage value for the install's tap (key `strait.installTap`, B28): `{"at":<epoch ms>,"clickId":…,"sent":[…]}`.
func installTapValue(_ clickId: String, at: Double, sent: [Int] = []) -> String {
    let obj: [String: Any] = ["clickId": clickId.lowercased(), "at": at == at.rounded(.down) ? Int64(at) as Any : at, "sent": sent]
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
          let s = String(data: data, encoding: .utf8) else { return "" }
    return s
}

/// A "came back" note due now (contract B28).
struct ReturnNote: Equatable {
    let day: Int
    let clickId: String
    let openId: String
}

/// The "came back" note due now (contract B28), or nil: the install tap (`stored`, see
/// `installTapValue`) is readable, `day` = whole days since the install open is 1, 7 or 30, and
/// that day was not sent yet. At most three per install, ever.
func returnNote(_ stored: String?, now: Double) -> ReturnNote? {
    guard let stored = stored, let data = stored.data(using: .utf8),
          let obj = (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) as? [String: Any],
          let clickId = obj["clickId"] as? String, isClickId(clickId),
          let at = jsonNumber(obj["at"]), at.isFinite, at > 0, now >= at
    else { return nil }
    let days = ((now - at) / DAY_MS).rounded(.down)
    guard let day = RETURN_DAYS.first(where: { Double($0) == days }) else { return nil }
    if let sent = obj["sent"] as? [Any], sent.contains(where: { jsonNumber($0) == Double(day) }) { return nil }
    let id = clickId.lowercased()
    return ReturnNote(day: day, clickId: id, openId: "r\(day)-\(id)")
}

/// B29: how long after a link open the app can confirm the screen it opened.
let SCREEN_WINDOW_MS: Double = 30_000

/// The last link open the SDK reported (B29), kept in memory only.
struct LinkOpenMark: Equatable {
    let openId: String
    let at: Double
}

/// What a `screenShown` call sends (B29).
struct ScreenNote: Equatable {
    let openId: String
    let screen: String
}

/// The screen note for the last link open (contract B29), or nil: `name` is 1-64 of `A-Z a-z 0-9 _ . : / -`
/// exactly (no trimming), `last` has a non-empty `openId` and a finite `at`, and `now` is 0 to SCREEN_WINDOW_MS after it.
func screenNote(_ name: String, last: LinkOpenMark?, now: Double) -> ScreenNote? {
    let bytes = Array(name.utf8)
    guard (1...64).contains(bytes.count), bytes.allSatisfy({ b in
        (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || (b >= 0x30 && b <= 0x39) || "_.:/-".utf8.contains(b)
    }), let last = last, !last.openId.isEmpty, last.at.isFinite else { return nil }
    let age = now - last.at
    return age >= 0 && age <= SCREEN_WINDOW_MS ? ScreenNote(openId: last.openId, screen: name) : nil
}

/// True when the remembered tap (`stored`, see `rememberTap`) is set but can no
/// longer be used: unreadable, malformed, or opened more than
/// `ATTRIBUTION_WINDOW_MS` before `now` (or after it). The SDK then deletes it
/// instead of keeping it on the device (contract B18).
func staleTap(_ stored: String?, now: Double) -> Bool {
    guard let stored = stored, !stored.isEmpty else { return false }
    return eventClickId(stored, now: now) == nil
}

/// The URL an SDK reports to the engine (`/v1/open`, `/v1/resolve`) or saves in
/// the open queue (contract B18): the query string and fragment are removed,
/// except the first `utm_source` pair, kept byte for byte, because the engine
/// reads it for channel attribution. The engine keeps nothing else from the
/// query: it stores host + path only. The query is what sits before any '#',
/// between the first and second '?'. Works on UTF-8 bytes (the delimiters are
/// ASCII), so the result matches every other SDK exactly.
func reportUrl(_ url: String) -> String {
    var bytes = Array(url.utf8)
    if let hash = bytes.firstIndex(of: UInt8(ascii: "#")) { bytes = Array(bytes[..<hash]) }
    guard let q = bytes.firstIndex(of: UInt8(ascii: "?")) else { return String(decoding: bytes, as: UTF8.self) }
    let base = Array(bytes[..<q])
    let rest = bytes[(q + 1)...]
    let query = rest.split(separator: UInt8(ascii: "?"), maxSplits: 1, omittingEmptySubsequences: false).first ?? []
    let key = Array("utm_source".utf8)
    for pair in query.split(separator: UInt8(ascii: "&"), omittingEmptySubsequences: false) {
        let name = pair.firstIndex(of: UInt8(ascii: "=")).map { pair[pair.startIndex..<$0] } ?? pair
        if Array(name) == key {
            return String(decoding: base + [UInt8(ascii: "?")] + Array(pair), as: UTF8.self)
        }
    }
    return String(decoding: base, as: UTF8.self)
}

/// The tap id to remember after an attributed open the engine answered
/// (contract B16): the reply's `clickId` when it is a valid tap id
/// (lower-cased); else `fallback` when valid (a tap id the SDK already knew,
/// e.g. the Play referrer's — so an older engine that returns none keeps B15);
/// else nil, which forgets the remembered tap (the newer touch wins).
func replyClickId(_ reply: Any?, fallback: String? = nil) -> String? {
    if let r = reply as? String, isClickId(r) { return r.lowercased() }
    if let f = fallback, isClickId(f) { return f.lowercased() }
    return nil
}

/// The referral code in a matched deferred reply (`/v1/match`,
/// `/v1/handoff/claim`), or nil (contract B21, proposal). Only a valid code
/// (1-64 letters, digits, - or _) counts, kept exactly as sent; anything
/// else, or an engine that sends no `referralCode`, gives nil.
func replyReferralCode(_ reply: Any?) -> String? {
    guard let r = reply as? String, (1...64).contains(r.utf8.count),
          r.utf8.allSatisfy({ ($0 >= 0x30 && $0 <= 0x39) || ($0 >= 0x41 && $0 <= 0x5A) || ($0 >= 0x61 && $0 <= 0x7A) || $0 == 0x2D || $0 == 0x5F })
    else { return nil }
    return r
}

/// The `match` of a matched deferred reply, as sent, when it has a string
/// method and confidence; else nil (engine ADR 0081).
func replyMatch(_ reply: Any?) -> MatchInfo? {
    guard let m = reply as? [String: Any], let method = m["method"] as? String,
          let confidence = m["confidence"] as? String else { return nil }
    return MatchInfo(method: method, confidence: confidence)
}

/// The engine's IPv4-only match URL in an unmatched first-launch `/v1/match` reply (contract B24,
/// engine ADR 0101), or nil. Only an `https` URL whose path is exactly `/v1/match`, no query.
func replyIpv4Match(_ reply: Any?) -> URL? {
    guard let s = reply as? String, s.count <= 200, let c = URLComponents(string: s), c.scheme == "https",
          let host = c.host, !host.isEmpty, c.path == "/v1/match", c.query == nil, c.fragment == nil, c.user == nil else { return nil }
    return c.url
}

/// Whether a failed report should be kept for retry: no answer (nil), 429 or 5xx.
func shouldRetryReport(_ status: Int?) -> Bool {
    guard let status = status else { return true }
    return status == 429 || status >= 500
}

/// C1 backoff: the first hold after a 429/5xx is 15-30 s; each one in a row doubles it, up to `RETRY_MAX_MS`.
let RETRY_BASE_MS = 30_000
/// C1 backoff: never hold the queue longer than 1 hour (Retry-After included).
let RETRY_MAX_MS = 3_600_000

/// How long to hold the open/event queue after the `failures`-th 429/5xx answer in a row
/// (contract B14, C1, shared-spec ADR 0005). Exponential with equal jitter:
/// step = min(RETRY_MAX_MS, RETRY_BASE_MS × 2^(failures−1)), wait floor(step/2 + random × step/2),
/// so phones that failed together spread out. A Retry-After in whole seconds (1-9 ASCII digits,
/// spaces trimmed; an HTTP date or anything else is ignored) is a floor. Never more than RETRY_MAX_MS.
/// `random` is in [0, 1] (the platform's random number).
func retryDelayMs(failures: Int, retryAfter: String?, random: Double) -> Int {
    let n = min(max(failures, 1), 17)
    let half = Double(min(RETRY_MAX_MS, RETRY_BASE_MS << (n - 1))) / 2
    let r = random > 0 ? min(random, 1) : 0 // NaN → 0
    let backoff = Int((half + r * half).rounded(.down))
    let s = retryAfter?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    let digits = (1...9).contains(s.utf8.count) && s.utf8.allSatisfy { $0 >= 0x30 && $0 <= 0x39 }
    let server = digits ? min(Int(s)!, RETRY_MAX_MS / 1000) * 1000 : 0
    return min(RETRY_MAX_MS, max(backoff, server))
}

/// A unique id for one link open (the engine de-duplicates retries by it):
/// `o_<base36 ms>_<12 × [a-z0-9]>`.
func newOpenId(_ now: Double, random: () -> Double = { Double.random(in: 0..<1) }) -> String {
    let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
    var r = ""
    for _ in 0..<12 { r.append(alphabet[min(35, Int(random() * 36))]) }
    return "o_\(String(Int64(now), radix: 36))_\(r)"
}

/// A unique id for one conversion event when the app gives none (contract B13a): the engine
/// stores an eventId once, so a retried send is never counted twice. Same shape as newOpenId.
func newEventId(_ now: Double, random: () -> Double = { Double.random(in: 0..<1) }) -> String {
    "e" + newOpenId(now, random: random).dropFirst()
}

/// What `start()` does with the once-per-install flag (contract B6a, shared-spec ADR 0003).
struct FirstLaunchState: Equatable {
    /// Run the once-per-install deferred check / count this launch as the install's first.
    let firstLaunch: Bool
    /// Set `strait.deferredChecked` to "" first: the storage came back from another install.
    let clearFlag: Bool
    /// Then write this to `strait.installTime` (nil = leave it).
    let storeInstallTime: String?
}

/// B6a: storage restored from a backup of another install (a restored iPhone) brings back
/// `strait.deferredChecked`. The app's install time, stored next to it, tells: a different
/// stored time = a new install, so the check runs again. No stored time (an app updated from
/// an older SDK) = adopt it, never a new install. Unknown install time (nil, 0, negative, not
/// finite) = the B6 rule alone.
func firstLaunchState(flag: String?, stored: String?, installTime: Double?) -> FirstLaunchState {
    // A fraction of a ms is truncated; anything past Int64 is no real time (and would trap).
    let t = installTime.flatMap { $0.isFinite && $0 >= 1 && $0 < 9.2e18 ? String(Int64($0)) : nil }
    let stored = stored?.isEmpty == false ? stored : nil
    if flag != "1" { return FirstLaunchState(firstLaunch: true, clearFlag: false, storeInstallTime: t != stored ? t : nil) }
    guard let t = t, t != stored else { return FirstLaunchState(firstLaunch: false, clearFlag: false, storeInstallTime: nil) }
    if stored == nil { return FirstLaunchState(firstLaunch: false, clearFlag: false, storeInstallTime: t) }
    return FirstLaunchState(firstLaunch: true, clearFlag: true, storeInstallTime: t)
}

/// The workspace's live paste-handoff choice in a `/v1/match` reply (B19):
/// `ios.pasteHandoff`, set in Dashboard Settings -> iPhone installs. Anything
/// else (an older engine without the field, a non-boolean) means off. The SDK
/// reads it on each check and never stores it, so no app release is needed.
func replyPasteHandoff(_ reply: [String: Any]) -> Bool {
    (reply["ios"] as? [String: Any])?["pasteHandoff"] as? Bool == true
}

/// The workspace's live iPhone deferred-link choice (Dashboard Settings ->
/// iPhone installs) as the engine reported it in a `/v1/match` reply (B19).
/// For display and diagnostics only: the SDK itself acts on each reply and
/// never stores the choice.
public struct InstallSettings: Equatable {
    /// `ios.deviceMatching`: the tap page records device signals and the match may use them.
    public let deviceMatching: Bool
    /// `ios.pasteHandoff`: "Get the app" copies a one-time link the SDK may claim.
    public let pasteHandoff: Bool
    /// When the reply was received (ms since 1970).
    public let at: Double

    public init(deviceMatching: Bool, pasteHandoff: Bool, at: Double) {
        self.deviceMatching = deviceMatching
        self.pasteHandoff = pasteHandoff
        self.at = at
    }

    /// One of the four combinations, as the dashboard names them.
    public var summary: String {
        switch (deviceMatching, pasteHandoff) {
        case (true, true): return "Device matching first, then paste handoff"
        case (true, false): return "Device matching only"
        case (false, true): return "Paste handoff only"
        case (false, false): return "Neither (no deferred link on iPhone)"
        }
    }
}

/// The `ios` object of a `/v1/match` reply, or nil when the reply has none
/// (an older engine, or a non-iOS platform). A missing or non-boolean field
/// reads as off, like `replyPasteHandoff`.
func replyInstallSettings(_ reply: [String: Any], at: Double) -> InstallSettings? {
    guard let ios = reply["ios"] as? [String: Any] else { return nil }
    return InstallSettings(deviceMatching: ios["deviceMatching"] as? Bool == true,
                           pasteHandoff: ios["pasteHandoff"] as? Bool == true, at: at)
}

/// A clipboard-boost handoff token as the tap page mints it: 128 random bits, base64url (B19).
private let handoffToken = try! NSRegularExpression(pattern: "^[A-Za-z0-9_-]{22}$")
private let handoffLink = try! NSRegularExpression(
    pattern: "^([A-Za-z][A-Za-z0-9+.-]*)://([^/?#\\s]+)/h/([^/?#\\s]*)/?(?:[?#]\\S*)?$"
)

/// The handoff token inside text read from the clipboard (contract B19), or
/// nil. Only a Strait handoff link counts: `https://<link host>/h/<token>`,
/// where the host is one of this app's link hosts (`normalizeLinkHosts`), the
/// path is exactly `/h/<22 base64url chars>` (one trailing slash allowed), and
/// the whole text (trimmed) is that one URL. A query or fragment after it is
/// ignored. Scheme and host compare case-insensitively; path and token don't.
func parseHandoffUrl(_ text: String?, linkHosts: [String]) -> String? {
    guard let text = text else { return nil }
    let s = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !s.isEmpty, s.utf16.count <= 2048 else { return nil }
    let ns = s as NSString
    guard let m = handoffLink.firstMatch(in: s, range: NSRange(location: 0, length: ns.length)) else { return nil }
    guard ns.substring(with: m.range(at: 1)).lowercased() == "https" else { return nil }
    let host = ns.substring(with: m.range(at: 2)).lowercased()
    guard linkHosts.contains(where: { $0.lowercased() == host }) else { return nil }
    let token = ns.substring(with: m.range(at: 3))
    let tn = token as NSString
    return handoffToken.firstMatch(in: token, range: NSRange(location: 0, length: tn.length)) != nil ? token : nil
}

/// A link arriving this soon after the app came back to the front came "from background".
let RESUME_WINDOW_MS: Double = 2000
/// Pauses shorter than this are the OS delivering the link, not the user leaving.
let TRANSIENT_PAUSE_MS: Double = 1000

/// Tracks app lifecycle to label a link delivered while the app is running.
/// The OS can wrap link delivery in a brief pause/resume, and the link can
/// arrive before or after the resume: a pause under `TRANSIENT_PAUSE_MS` is
/// that delivery (app was on screen); a longer one means the user had left.
/// Times are milliseconds.
final class AppStateTracker {
    private var state: AppLifecycleState = .active
    private var backgroundAt = -Double.infinity
    private var resumeAt = -Double.infinity
    private var backgroundFor: Double = 0

    init() {}

    func onState(_ s: AppLifecycleState, now: Double) {
        if s != .active && state == .active { backgroundAt = now }
        if s == .active && state != .active {
            resumeAt = now
            backgroundFor = now - backgroundAt
        }
        state = s
    }

    /// Label for a link delivered (while running) at `now`.
    func classify(_ now: Double) -> AppStateAtLink {
        var away: Double?
        if state != .active { away = now - backgroundAt }
        else if now - resumeAt <= RESUME_WINDOW_MS { away = backgroundFor }
        if let away = away, away >= TRANSIENT_PAUSE_MS { return .background }
        return .foreground
    }
}

/// The longest user id the SDK sends (after trimming, in UTF-16 units); a longer one is not sent (engine ADR 0110).
let USER_ID_MAX = 128

/// What `setUserId(_:)` sends with later events (B27): `userId` + `userIdHashed`.
struct UserIdField: Equatable {
    var userId: String
    var userIdHashed: Bool
}

/// B27 v16 (shared-spec ADR 0011): lower case per code point, no context, no language, so every runtime agrees:
/// `İ` → `i̇` (i + U+0307) and `Σ` → `σ` first. The Swift 6 stdlib already lowers this way; older iOS runtimes lowered
/// through ICU, whose final-sigma rule gives `ς` at the end of a word.
func lowerEmail(_ s: String) -> String {
    var out = String.UnicodeScalarView()
    for u in s.unicodeScalars {
        switch u {
        case "\u{0130}": out.append("i"); out.append("\u{0307}")
        case "\u{03A3}": out.append("\u{03C3}")
        default: out.append(u)
        }
    }
    return String(out).lowercased()
}

/// B27 (shared-spec ADR 0009, ADR 0010): what `setUserId(id)` sends with later events, or nil (nothing sent).
/// Trimmed; empty, longer than USER_ID_MAX or holding a control character = nil. An email (any `@`, `＠` or `﹫`)
/// is sent as the SHA-256 hex of `lowerEmail` of it, a phone number (`phoneNumberForm`) as the SHA-256 hex of its
/// canonical form: `userIdHashed: true`, the raw value never leaves the device.
func userIdField(_ id: String?) -> UserIdField? {
    guard let t = id?.trimmingCharacters(in: jsTrimSet), !t.isEmpty, t.utf16.count <= USER_ID_MAX else { return nil }
    let scalars = t.unicodeScalars
    // On code points, never grapheme clusters: "a@\u{200C}b" holds no Character "@".
    if scalars.contains(where: { $0 == "@" || $0 == "\u{FF20}" || $0 == "\u{FE6B}" }) { return UserIdField(userId: sha256Hex(lowerEmail(t)), userIdHashed: true) }
    if let phone = phoneNumberForm(t) { return UserIdField(userId: sha256Hex(phone), userIdHashed: true) }
    if scalars.contains(where: { $0.value < 0x20 || $0.value == 0x7F }) { return nil }
    return UserIdField(userId: t, userIdHashed: false)
}

/// The zero of each run of ten decimal digits B27 reads: ASCII, Arabic-Indic, Eastern Arabic-Indic, Devanagari, Bengali, Gurmukhi, Gujarati, Oriya, Tamil, Telugu, Kannada, Malayalam, full-width.
private let digitZeros: [UInt16] = [0x30, 0x660, 0x6F0, 0x966, 0x9E6, 0xA66, 0xAE6, 0xB66, 0xBE6, 0xC66, 0xCE6, 0xD66, 0xFF10]

/// Characters a written phone number may hold between its digits (B27 v15): spaces, dashes (incl. Japanese ー), dots, brackets, slashes, invisible marks.
private func isPhoneSeparator(_ c: UInt16) -> Bool {
    c == 0x20 || c == 0x28 || c == 0x29 || c == 0x2D || c == 0x2E || c == 0x2F || c == 0xA0 ||
        (0x2000...0x2015).contains(c) || (0x202A...0x202F).contains(c) || c == 0x205F || c == 0x2060 || (0x2066...0x2069).contains(c) ||
        c == 0xAD || c == 0x61C || c == 0x30FC || c == 0xFF70 || c == 0x2212 || c == 0x3000 || c == 0xFEFF || c == 0xFF08 || c == 0xFF09 || (0xFF0D...0xFF0F).contains(c)
}

/// B27 v15 (shared-spec ADR 0010): the canonical form of a phone number, or nil when `t` is not one. After an
/// optional `tel:` (any ASCII case), `t` may hold only decimal digits (any `digitZeros` run), separators and one
/// `+` / `＋` before the first digit, with 8-15 digits (8-17 when they start with the international `00` and there
/// is no `+`). Form: `+` and the digits when written with `+`; `+` and the digits after `00`; else the digits
/// (ASCII). Walks UTF-16 units, like every other SDK (all listed code points are in the BMP).
func phoneNumberForm(_ t: String) -> String? {
    var units = Array(t.utf16)
    if units.count >= 4, String(decoding: units[0..<4], as: UTF16.self).lowercased() == "tel:", units[0..<4].allSatisfy({ $0 < 0x80 }) {
        units.removeFirst(4)
    }
    var plus = false
    var digits = ""
    for c in units {
        if let zero = digitZeros.first(where: { c >= $0 && c <= $0 + 9 }) { digits.append(String(c - zero)) }
        else if (c == 0x2B || c == 0xFF0B) && !plus && digits.isEmpty { plus = true }
        else if !isPhoneSeparator(c) { return nil }
    }
    let zeroZero = !plus && digits.hasPrefix("00")
    guard digits.count >= 8, digits.count <= (zeroZero ? 17 : 15) else { return nil }
    return plus ? "+" + digits : zeroZero ? "+" + digits.dropFirst(2) : digits
}

/// What JavaScript's `String.prototype.trim` strips, exactly (vectors v14): not U+001C-U+001F, U+0085 or U+200B.
private let jsTrimSet: CharacterSet = {
    var s = CharacterSet(charactersIn: "\u{20}\u{A0}\u{1680}\u{2028}\u{2029}\u{202F}\u{205F}\u{3000}\u{FEFF}")
    s.insert(charactersIn: "\u{09}"..."\u{0D}")
    s.insert(charactersIn: "\u{2000}"..."\u{200A}")
    return s
}()

/// SHA-256 of the UTF-8 bytes of `s`, lower-case hex (CryptoKit, part of the OS).
func sha256Hex(_ s: String) -> String {
    SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
}

/// B33: storage value of the last push token sent (key `strait.pushToken`): `{"at":<epoch ms>,"token":…}`.
func pushTokenValue(_ token: String, at: Double) -> String {
    let obj: [String: Any] = ["token": token, "at": at == at.rounded(.down) ? Int64(at) as Any : at]
    guard let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
          let s = String(data: data, encoding: .utf8) else { return "" }
    return s
}

/// B33: whether `token` should be sent at `now`, and the token it replaces. Sent when it differs from the last
/// one sent, or that send is 24 hours old or more (at most one request a day keeps the engine's "last seen" fresh).
func pushTokenDue(_ stored: String?, token: String, now: Double) -> (send: Bool, previousToken: String?) {
    var last: [String: Any]?
    if let s = stored, !s.isEmpty, let d = s.data(using: .utf8) { last = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] }
    let lastToken = (last?["token"] as? String).flatMap { $0.isEmpty ? nil : $0 }
    let at = (last?["at"] as? NSNumber).flatMap { CFGetTypeID($0) == CFBooleanGetTypeID() ? nil : $0.doubleValue }
    if lastToken != token { return (true, lastToken) }
    guard let at = at, at.isFinite else { return (true, nil) }
    return (now < at || now - at >= 86_400_000, nil)
}

/// B33: the install tap's id from `strait.installTap` (B28), or nil.
func installTapClickId(_ stored: String?) -> String? {
    guard let s = stored, !s.isEmpty, let d = s.data(using: .utf8),
          let id = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["clickId"] as? String,
          isClickId(id) else { return nil }
    return id.lowercased()
}

/// B33: an APNs device token (`didRegisterForRemoteNotificationsWithDeviceToken`) as lower-case hex.
func apnsTokenHex(_ data: Data) -> String { data.map { String(format: "%02x", $0) }.joined() }
