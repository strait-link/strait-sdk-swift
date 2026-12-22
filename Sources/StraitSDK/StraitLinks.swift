import Foundation
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Public types

/// direct = the app was opened by a link; deferred = link tapped before install.
public enum LinkKind: String, Equatable {
    case direct, deferred
}

/// One event type for every link the app receives (SDK-CONTRACT B9).
public struct LinkEvent: Equatable {
    public let id: String
    public let kind: LinkKind
    /// appLink: verified https link opened the app directly ·
    /// customScheme: a browser handed off to the app (yourapp://…) ·
    /// fingerprint: how a deferred link was found on iOS.
    public let route: LinkRoute
    /// What the app was doing when the link arrived.
    public let appState: AppStateAtLink
    public let matched: Bool
    /// Why it didn't match: not_found, expired, password_protected, no_match, network, invalid_url, …
    public let reason: String?
    /// The URL the OS gave the app (direct links).
    public let rawUrl: String?
    /// The destination to navigate to.
    public let url: String?
    public let path: String?
    public let params: [String: String]?
    public let linkId: String?
    /// Time spent resolving, ms.
    public let ms: Double
    /// When the link arrived, ms since 1970.
    public let at: Double
    /// Deferred links only: the referral code the tap carried (the tap's
    /// `?strait_ref=`, else the link's `referralCode`), when the engine sends
    /// one. Who invited this install; reward them from your server (the
    /// `referral.converted` webhook). Referrals are a preview (contract B21).
    public internal(set) var referralCode: String? = nil
    /// Deferred links only: how the engine matched and how sure it is, e.g.
    /// method "fingerprint", confidence "probable". nil when not
    /// matched or the engine doesn't send it (engine ADR 0081).
    public internal(set) var match: MatchInfo? = nil
    /// J15: the engine's `appUpdate.ios` for this link; checked when the event is emitted.
    var appUpdate: AppUpdateRule? = nil
}

/// How the engine matched a deferred link and how sure it is (engine ADR 0081).
/// `method`: install_referrer · clipboard · fingerprint · test.
/// `confidence`: exact · high · probable (clipboard is exact).
public struct MatchInfo: Equatable {
    public let method: String
    public let confidence: String
}

/// Fired the moment a link arrives, before it's resolved (resolving can take a
/// second or more on slow networks): show an "Opening link…" state until the
/// matching `LinkEvent` (same `id`) arrives.
public struct LinkStart: Equatable {
    public let id: String
    public let kind: LinkKind
    public let appState: AppStateAtLink
    public let rawUrl: String?
    public let at: Double
}

/// Persistent key/value storage for the once-per-install flag and the
/// pending open reports.
public protocol StraitStorage {
    func getItem(_ key: String) -> String?
    func setItem(_ key: String, _ value: String)
}

/// The default storage.
public struct UserDefaultsStorage: StraitStorage {
    public let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }
    public func getItem(_ key: String) -> String? { defaults.string(forKey: key) }
    public func setItem(_ key: String, _ value: String) { defaults.set(value, forKey: key) }
}

/// In-memory storage (tests, or apps that persist the flag themselves).
public final class MemoryStorage: StraitStorage {
    private let lock = NSLock()
    private var data: [String: String] = [:]
    public init() {}
    public func getItem(_ key: String) -> String? {
        lock.lock(); defer { lock.unlock() }
        return data[key]
    }
    public func setItem(_ key: String, _ value: String) {
        lock.lock(); defer { lock.unlock() }
        data[key] = value
    }
}

public struct StraitHTTPResponse {
    public let status: Int
    public let data: Data
    /// The `Retry-After` response header, if any (the open/event queue waits at least this long, C1).
    public let retryAfter: String?
    public init(status: Int, data: Data, retryAfter: String? = nil) {
        self.status = status
        self.data = data
        self.retryAfter = retryAfter
    }
}

/// HTTP behind one method so tests (and custom stacks) can swap it.
public protocol StraitTransport {
    func send(_ request: URLRequest, completion: @escaping (Result<StraitHTTPResponse, Error>) -> Void)
}

/// The default transport.
public struct URLSessionTransport: StraitTransport {
    public let session: URLSession
    public init(session: URLSession = .shared) { self.session = session }
    public func send(_ request: URLRequest, completion: @escaping (Result<StraitHTTPResponse, Error>) -> Void) {
        session.dataTask(with: request) { data, response, error in
            if let error = error { return completion(.failure(error)) }
            let http = response as? HTTPURLResponse
            completion(.success(StraitHTTPResponse(
                status: http?.statusCode ?? 0, data: data ?? Data(), retryAfter: http?.value(forHTTPHeaderField: "Retry-After")
            )))
        }.resume()
    }
}

/// Returned by `onLink` / `onLinkStart`; call `cancel()` to unsubscribe.
public final class StraitSubscription {
    private var onCancel: (() -> Void)?
    init(_ onCancel: @escaping () -> Void) { self.onCancel = onCancel }
    public func cancel() {
        onCancel?()
        onCancel = nil
    }
}

public struct StraitLinksConfig {
    /// Workspace publishable key (`st_pub_live_…`), Dashboard → Get started.
    public var publishableKey: String
    /// Your Strait link host, e.g. https://go.yourbrand.com
    public var endpoint: String
    /// Extra hosts that serve your short links (custom domains, coming soon), as
    /// `https://go.brand.com` or `go.brand.com`.
    public var linkHosts: [String]
    /// Persists `strait.deferredChecked` and `strait.pendingOpens`. Default: `UserDefaults.standard`.
    public var storage: StraitStorage
    public var transport: StraitTransport
    /// Clock in ms since 1970.
    public var now: () -> Double
    /// Device fields for the deferred match / fingerprint report.
    public var device: () -> DeviceFields
    /// Sent as `platform` to the engine.
    public var platform: String
    /// Where callbacks run. Default main; nil = whatever thread finished the work.
    public var callbackQueue: DispatchQueue?
    /// `start` observes UIApplication notifications for app-state labelling
    /// (UIKit platforms only). Turn off to feed `onAppState` yourself.
    public var observeLifecycle: Bool
    /// Deprecated and ignored. The paste handoff (contract B19) is chosen by the
    /// customer in Dashboard Settings -> iPhone installs and read live from the
    /// engine on the once-per-install deferred check (the `/v1/match` reply's
    /// `ios.pasteHandoff`), so turning it on or off needs no app release. When it
    /// is on and device matching finds nothing (or is off), the SDK asks iOS (no
    /// prompt) whether a web URL is on the clipboard and only then reads it, which
    /// shows iOS's "Allow Paste" prompt. Kept so existing code still compiles.
    @available(*, deprecated, message: "Ignored: the paste handoff is switched on or off in Dashboard Settings -> iPhone installs and read from the engine at runtime.")
    public var clipboardBoost: Bool {
        get { legacyClipboardBoost }
        set { legacyClipboardBoost = newValue }
    }
    private var legacyClipboardBoost: Bool
    /// The clipboard (tests swap it). Default `UIPasteboard.general`.
    public var pasteboard: StraitPasteboard
    /// What the app runs on, sent as `deviceClass` with the open reports that record a tap:
    /// "tablet" on an iPad, "phone" on an iPhone, nil elsewhere. iPadOS Safari sends a Mac
    /// user agent, so only the app can tell the engine it is an iPad (engine ADR 0039).
    public var deviceClass: String?
    /// The app's install time in epoch ms, or nil when unknown (contract B6a). A phone restored
    /// from a backup brings back `strait.deferredChecked`; the SDK stores this time next to it
    /// and runs the once-per-install deferred check again when it changed. Default:
    /// `markerInstallTime()`, which needs no app change.
    public var installTime: () -> Double?
    /// The app's version (`CFBundleShortVersionString`), sent as `appVersion` with every request that
    /// records an app open or install, so support can see which app version a customer runs. Trimmed
    /// and capped at 64 characters; not sent when empty or not printable ASCII. Default: `currentAppVersion()`.
    public var appVersion: String?
    /// For SDKs built on this one (the Capacitor plugin): the name and version sent as `sdkVersion` instead of
    /// `StraitLinks.sdkVersion`, e.g. `"capacitor/0.4.3"` (contract B25), so support can tell a wrapper's app
    /// from a native one. Same rule as `appVersion`; nil or unusable = this SDK's version. Apps leave it nil.
    public var sdkVersion: String?
    /// Consent first (contract B31, shared-spec ADR 0015): true = no answer stored yet reads as off, so
    /// nothing about the device or the person is sent until the app calls `setEnabled(true)` after the person
    /// agreed (DPDP / GDPR). The answer is kept in `storage`. Default false: on until `setEnabled(false)`.
    public var waitForConsent: Bool
    /// GAP-3 (engine ADR 0264): Apple Search Ads. Return iOS's AdServices token and the SDK sends it with the
    /// install, so Strait can ask Apple whether Search Ads brought it (campaign, ad group, keyword). Called once, on the
    /// install's first launch, off the main thread: `asaToken: { try? AAAttribution.attributionToken() }`
    /// (`import AdServices`, iOS 14.3+). The SDK does not import AdServices itself. Default: not sent.
    public var asaToken: () -> String?

    public init(
        publishableKey: String,
        endpoint: String,
        linkHosts: [String] = [],
        storage: StraitStorage = UserDefaultsStorage(),
        transport: StraitTransport = URLSessionTransport(),
        now: @escaping () -> Double = { Date().timeIntervalSince1970 * 1000 },
        device: @escaping () -> DeviceFields = { Thread.isMainThread ? collectDevice() : DispatchQueue.main.sync(execute: collectDevice) },
        platform: String = "ios",
        callbackQueue: DispatchQueue? = .main,
        observeLifecycle: Bool = true,
        clipboardBoost: Bool = false,
        pasteboard: StraitPasteboard = SystemPasteboard(),
        deviceClass: String? = currentDeviceClass(),
        installTime: @escaping () -> Double? = { StraitLinksConfig.markerInstallTime() },
        appVersion: String? = currentAppVersion(),
        sdkVersion: String? = nil,
        waitForConsent: Bool = false,
        asaToken: @escaping () -> String? = { nil }
    ) {
        self.publishableKey = publishableKey
        self.endpoint = endpoint
        self.linkHosts = linkHosts
        self.storage = storage
        self.transport = transport
        self.now = now
        self.device = device
        self.platform = platform
        self.callbackQueue = callbackQueue
        self.observeLifecycle = observeLifecycle
        self.legacyClipboardBoost = clipboardBoost
        self.pasteboard = pasteboard
        self.deviceClass = deviceClass
        self.installTime = installTime
        self.appVersion = appVersion
        self.sdkVersion = sdkVersion
        self.waitForConsent = waitForConsent
        self.asaToken = asaToken
    }

    /// The default `installTime` (contract B6a): the creation time, in whole ms, of the marker
    /// file `Strait/install-time` under `directory` (default: Application Support), created on
    /// first read in a folder marked `isExcludedFromBackup`. An app update keeps it; a reinstall
    /// or a phone restored from a backup has no marker, so it gets a new time. iOS has no install
    /// time API. nil when the file can't be created or read.
    public static func markerInstallTime(in directory: URL? = nil) -> Double? {
        let fm = FileManager.default
        guard let base = directory ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else { return nil }
        var folder = base.appendingPathComponent("Strait", isDirectory: true)
        let file = folder.appendingPathComponent("install-time")
        func created() -> Double? {
            guard let date = try? file.resourceValues(forKeys: [.creationDateKey]).creationDate else { return nil }
            return (date.timeIntervalSince1970 * 1000).rounded(.down)
        }
        if let t = created() { return t }
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            // Never replaces a marker another instance created meanwhile (its time stays).
            try? Data().write(to: file, options: .withoutOverwriting)
        } catch {
            return nil
        }
        return created()
    }
}

enum StraitLinksError: Error {
    case badEndpoint, badBody
    /// The app turned Strait off (`setEnabled(false)`): nothing is sent.
    case disabled
}

// MARK: - Client

/// The Strait deep-link client: direct links (Universal Links, custom scheme),
/// deferred links (once per install) and analytics. A port of the React
/// Native `createStrait`; never throws to the app.
public final class StraitLinks {
    public static let deferredFlag = "strait.deferredChecked"
    /// Open reports that didn't get through, retried later (JSON array).
    public static let queueKey = "strait.pendingOpens"
    /// The tap id of the last attributed link open, sent with conversion
    /// events for 7 days (contract B15): `{"clickId":…,"at":<ms>}`.
    public static let tapKey = "strait.lastTap"
    /// The app's install time stored next to the flag (contract B6a), decimal epoch ms.
    public static let installTimeKey = "strait.installTime"
    /// The opt-out switch (`setEnabled`): "0" = off; absent = on.
    public static let enabledKey = "strait.enabled"
    /// The tap id of the link that brought this install, kept once for the day 1 / 7 / 30 "came back"
    /// notes (contract B28): `{"at":<ms>,"clickId":…,"sent":[…]}`.
    public static let installTapKey = "strait.installTap"
    /// The last push token sent for uninstall tracking (contract B33): `{"at":<ms>,"token":…}`.
    public static let pushTokenKey = "strait.pushToken"
    /// The data key of Strait's daily silent push (uninstall tracking, B33).
    public static let uninstallCheckKey = "strait_uninstall_check"
    /// F43-1 (B30): the link the update gate withheld, `{"url","at","minVersion"}`, delivered after the update (24 h).
    public static let updateLinkKey = "strait.pendingUpdateLink"
    /// This SDK's version, sent as `sdkVersion` with every request that records an app open or
    /// install. Equals the newest `## X.Y.Z` in CHANGELOG.md (a test checks it): bump both together.
    public static let sdkVersion = "0.11.10"
    /// `sdkVersion` on the wire: this SDK names itself, `ios/<sdkVersion>` (B25, shared-spec ADR 0007), so the
    /// engine can tell it from React Native with the same number. A wrapper's own name wins.
    static let wireSdkVersion = "ios/\(sdkVersion)"

    let config: StraitLinksConfig
    let base: String
    private let linkHosts: [String]
    private let tracker = AppStateTracker()
    private let lock = NSLock()
    /// Serialises every read-modify-write of `strait.lastTap` (B18).
    private let tapLock = NSLock()
    /// Serialises writes of `strait.pendingUpdateLink` (F43-1, B30).
    private let updateLinkLock = NSLock()
    private var events: [LinkEvent] = []
    private var listeners: [(Int, (LinkEvent) -> Void)] = []
    private var startListeners: [(Int, (LinkStart) -> Void)] = []
    private var nextToken = 0
    /// Queue operations waiting to run, one at a time (see `serial`).
    private var queueOps: [(@escaping () -> Void) -> Void] = []
    private var queueBusy = false
    /// Completions of the flush that's queued or running, nil when none.
    private var flushWaiters: [() -> Void]?
    private var observers: [NSObjectProtocol] = []
    private var installSettings: InstallSettings?
    /// A direct link arrived in this launch (B6: the first-launch check then stays quiet).
    private var directArrived = false
    /// The first-launch check was skipped because the SDK was off: `setEnabled(true)` runs it. Guarded by `lock`.
    private var deferredDue = false
    /// C1: 429/5xx answers in a row to /v1/open and /v1/event, and the time (ms) before which
    /// the saved queue is not sent. In memory only; guarded by `lock`.
    private var failures = 0
    private var holdUntil: Double = 0
    /// B27: the app's own user (`setUserId`), already hashed when it was an email or phone. In memory only;
    /// guarded by `lock`.
    private var userId: UserIdField?
    /// B29: the last link open reported (direct, or the install's matched deferred open). In memory only;
    /// a screen note clears it. Guarded by `lock`.
    private var lastLinkOpen: LinkOpenMark?
    /// J15: the app's update handler, and whether this launch already asked for an update.
    private var updateHandler: ((AppUpdateInfo) -> Void)?
    private var updatePrompted = false
    /// B29 (ADR 0013): opens whose send waits for the engine's answer, by openId: sends still out, and the
    /// screen note to send once the last one is answered. Guarded by `lock`.
    private var openSends: [String: (count: Int, waiting: [() -> Void])] = [:]
    /// The jitter in `retryDelayMs` (tests fix it).
    var random: () -> Double = { Double.random(in: 0..<1) }

    public init(_ config: StraitLinksConfig) {
        self.config = config
        var base = config.endpoint
        while base.hasSuffix("/") { base.removeLast() }
        self.base = base
        self.linkHosts = normalizeLinkHosts(base, config.linkHosts)
    }

    deinit { removeObservers() }

    /// The workspace's iPhone deferred-link choice from the most recent
    /// `/v1/match` reply in this process (the first-launch check or
    /// `checkDeferred`), or nil before any answer. For a settings or debug
    /// screen; the SDK never stores it and acts on each reply as it arrives.
    public var lastInstallSettings: InstallSettings? { withLock { installSettings } }

    // MARK: Lifecycle

    /// Handles the launch link (pass the URL that launched the app from closed,
    /// e.g. from `connectionOptions` in `scene(_:willConnectTo:options:)`), then
    /// runs the deferred check once per install — skipped (but marked done)
    /// when the launch itself was a link — and sends any saved open reports.
    public func start(initialURL: URL? = nil, completion: (() -> Void)? = nil) {
        dropStaleTap(now: config.now())
        // B6a: the install time stored with the flag tells a restored backup of another
        // install from this one (then the check runs again). Cleared before the time is
        // written, so an app killed in between still gets its first launch next time.
        let s = firstLaunchState(
            flag: config.storage.getItem(Self.deferredFlag),
            stored: config.storage.getItem(Self.installTimeKey),
            installTime: config.installTime()
        )
        if s.clearFlag { config.storage.setItem(Self.deferredFlag, "") }
        if let t = s.storeInstallTime { config.storage.setItem(Self.installTimeKey, t) }
        let firstLaunch = s.firstLaunch
        // B28: a new install (or a restored backup of another one) starts without an install tap.
        if firstLaunch { locked(tapLock) { config.storage.setItem(Self.installTapKey, "") } }
        // Observed only now, so a foreground can't check a restored backup's install tap first.
        if config.observeLifecycle { observeAppLifecycle() }
        let finish = { [self] in
            checkReturn()
            flush(completion: nil)
            deliver { completion?() }
        }
        // F43-1 (B30): the link the update gate kept, once the app is new enough (within 24 h). Cleared first
        // (a clear that did not stick delivers nothing): one delivery ever. Then the launch link as usual.
        if let due = takeKeptUpdateLink() {
            handleUrl(due, appState: .closed, firstLaunch: false, completion: nil)
        }
        if let initial = initialURL {
            // Opened by a link on first launch = the user's intent right now: no
            // deferred check, but this open still counts as the install's first.
            if firstLaunch { config.storage.setItem(Self.deferredFlag, "1") }
            handleUrl(initial.absoluteString, appState: .closed, firstLaunch: firstLaunch) { _ in finish() }
        } else if firstLaunch && !isEnabled {
            // Opted out: not marked done, runs when switched back on.
            withLock { deferredDue = true }
            finish()
        } else if firstLaunch {
            firstCheck(finish)
        } else {
            finish()
        }
    }

    /// The once-per-install check; marked done only once the engine answered (offline → next launch).
    private func firstCheck(_ then: @escaping () -> Void) {
        runDeferred(record: true) { [self] e in
            // Switched off meanwhile: runs when back on.
            if e.reason == "disabled" { withLock { deferredDue = true } }
            else if e.reason != "network" { config.storage.setItem(Self.deferredFlag, "1") }
            then()
        }
    }

    // MARK: Opt-out

    /// The opt-out switch's current value (see `setEnabled`). Default true; false until the answer with
    /// `waitForConsent` (B31).
    public var isEnabled: Bool {
        guard let v = config.storage.getItem(Self.enabledKey) else { return !config.waitForConsent }
        return v != "0"
    }

    /// Opt-out switch for consent flows (default on, kept in `storage` across launches). Off: no
    /// open reports, no events, no deferred or clipboard matching, nothing remembered; reports saved
    /// earlier and the remembered tap are deleted. A link that carries its own destination still
    /// reaches `onLink`; a short link is looked up through /v1/lookup, which records nothing (no tap,
    /// no open, no tap id), so it still routes (`reason: "disabled"` only if that lookup fails). Back on: sending resumes, and a first-launch check skipped while off
    /// runs now. `completion` runs on the callback queue when that work is done. With
    /// `waitForConsent`, `setEnabled(true)` is the consent call (B31).
    public func setEnabled(_ enabled: Bool, completion: (() -> Void)? = nil) {
        // B33: read before the switch flips, so the engine can be asked to forget this phone's push token.
        let pushed = !enabled && isEnabled ? config.storage.getItem(Self.pushTokenKey) : nil
        config.storage.setItem(Self.enabledKey, enabled ? "1" : "0")
        guard enabled else {
            withLock { userId = nil; lastLinkOpen = nil }
            if let pushed = pushed, !pushed.isEmpty { forgetPushToken(pushed) }
            // Opting out also deletes what was saved to send later.
            // B28: and the install tap, so this install never sends a "came back" note again.
            locked(tapLock) {
                config.storage.setItem(Self.tapKey, "")
                config.storage.setItem(Self.installTapKey, "")
            }
            locked(updateLinkLock) { config.storage.setItem(Self.updateLinkKey, "") }
            return serial { [self] done in
                writeQueue([])
                done()
                deliver { completion?() }
            }
        }
        let finish = { [self] in flush { [self] in deliver { completion?() } } }
        let due: Bool = withLock {
            defer { deferredDue = false }
            return deferredDue
        }
        if due { firstCheck(finish) } else { finish() }
    }

    /// Your own user id, after your sign-in (contract B27): later `trackEvent` calls carry it to your
    /// app.event webhook, so you can join Strait events to your users. An email or phone number is hashed
    /// here (SHA-256, `userIdHashed: true`) and never leaves the device. Kept in memory only: call it again
    /// when the app starts with a user already signed in, and `setUserId(nil)` on sign-out. Ignored while
    /// opted out (`setEnabled(false)` also clears it). Never logged.
    public func setUserId(_ id: String?) {
        let field = userIdField(id)
        // The switch is read under the lock, so a concurrent setEnabled(false) can't leave an id behind.
        withLock { userId = isEnabled ? field : nil }
    }

    // MARK: Uninstall tracking (B33)

    /// Uninstall tracking (contract B33, off until your workspace turns it on): pass the APNs device token from
    /// `application(_:didRegisterForRemoteNotificationsWithDeviceToken:)` every launch (call
    /// `UIApplication.shared.registerForRemoteNotifications()`; silent pushes need no notification permission).
    /// Sent at most once a day or when it changes, with the install's tap, never while opted out. Strait then
    /// sends one silent push a day: check it with `StraitLinks.isUninstallCheck(userInfo)` and do nothing for it.
    public func setPushToken(_ deviceToken: Data, completion: (() -> Void)? = nil) {
        setPushToken(apnsTokenHex(deviceToken), completion: completion)
    }

    /// As `setPushToken(_ deviceToken: Data)`, with the token already in hex (or an FCM token on other platforms).
    public func setPushToken(_ token: String, completion: (() -> Void)? = nil) {
        let token = token.trimmingCharacters(in: .whitespacesAndNewlines)
        let platform = config.platform
        guard !token.isEmpty, platform == "ios" || platform == "android", isEnabled else { return deliver { completion?() } }
        let now = config.now()
        let due = pushTokenDue(config.storage.getItem(Self.pushTokenKey), token: token, now: now)
        guard due.send else { return deliver { completion?() } }
        var body: [String: Any] = ["publishableKey": config.publishableKey, "platform": platform, "token": token]
        if let prev = due.previousToken { body["previousToken"] = prev }
        if let clickId = installTapClickId(config.storage.getItem(Self.installTapKey)) { body["clickId"] = clickId }
        addVersions(&body, appVersion: config.appVersion, sdkVersion: config.sdkVersion)
        call("POST", "/v1/push-token", body) { [self] r in
            // Kept only after the engine took it (and only while still on); a failure retries at the next call.
            if case .success(let reply) = r, reply.ok, isEnabled { config.storage.setItem(Self.pushTokenKey, pushTokenValue(token, at: now)) }
            deliver { completion?() }
        }
    }

    /// True for Strait's daily uninstall-check silent push (`userInfo` of the remote notification).
    public static func isUninstallCheck(_ userInfo: [AnyHashable: Any]?) -> Bool {
        userInfo?[uninstallCheckKey] != nil
    }

    /// B33: switching off asks the engine to delete the push token (once, best effort) and forgets it here.
    private func forgetPushToken(_ stored: String) {
        config.storage.setItem(Self.pushTokenKey, "")
        guard let d = stored.data(using: .utf8),
              let token = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["token"] as? String, !token.isEmpty,
              config.platform == "ios" || config.platform == "android" else { return }
        let body: [String: Any] = ["publishableKey": config.publishableKey, "platform": config.platform, "token": token, "forget": true]
        call("POST", "/v1/push-token", body, lookupOnly: true) { _ in } // records nothing: allowed while off
    }

    /// Contract B29: call it on the screen your router opened for a link, within 30 s of the open, e.g.
    /// `strait.screenShown("ProductScreen")`. One note per link open (the first call wins); a name is 1-64
    /// of letters, digits and `_ . : / -`, anything else sends nothing. Nothing while switched off. Offline
    /// or busy, it is saved and retried like an open report.
    public func screenShown(_ name: String) {
        guard isEnabled else { return }
        let now = config.now()
        let note: ScreenNote? = withLock {
            let n = screenNote(name, last: lastLinkOpen, now: now)
            if n != nil { lastLinkOpen = nil } // one note per open
            return n
        }
        guard let note = note else { return }
        let rep = QueuedReport.screen(ScreenReport(
            openId: note.openId, screen: note.screen, platform: config.platform, at: Int64(now),
            appVersion: wireVersion(config.appVersion), sdkVersion: wireVersion(config.sdkVersion) ?? StraitLinks.wireSdkVersion
        ))
        // Never ahead of its open: while the open waits in the queue (offline), the note waits behind it.
        let send = { [self] in
            serial { [self] done in
                let q = readQueue()
                let behind = holdsOpen(q, note.openId)
                if behind && isEnabled { writeQueue(pruneOpenQueue(q + [rep], now: config.now()) { Double($0.at) }) }
                done()
                if !behind && isEnabled { report(rep) }
            }
        }
        // While the open's send is in flight, the note waits for its answer (then queued behind it if it failed).
        let inFlight: Bool = withLock {
            guard openSends[note.openId] != nil else { return false }
            openSends[note.openId]!.waiting.append(send)
            return true
        }
        if !inFlight { send() }
    }

    /// B29: an open's send to the engine starts; `openAnswered` once it is answered (and queued if it failed).
    private func openSending(_ id: String) {
        withLock { openSends[id, default: (0, [])].count += 1 }
    }

    private func openAnswered(_ id: String) {
        let ready: [() -> Void] = withLock {
            guard var s = openSends[id] else { return [] }
            s.count -= 1
            if s.count > 0 { openSends[id] = s; return [] }
            openSends[id] = nil
            return s.waiting
        }
        ready.forEach { $0() }
    }

    /// A link delivered while the app is running: Universal Link
    /// (`scene(_:continue:)` / `application(_:continue:restorationHandler:)`),
    /// custom scheme (`scene(_:openURLContexts:)` / `application(_:open:options:)`)
    /// or SwiftUI `onOpenURL`.
    public func handle(url: URL) {
        handle(urlString: url.absoluteString)
    }

    public func handle(urlString: String) {
        let appState = withLock { tracker.classify(config.now()) }
        handleUrl(urlString, appState: appState, firstLaunch: false, completion: nil)
    }

    /// The person tapped a push notification that carries a link (contract B32): call this from
    /// `userNotificationCenter(_:didReceive:withCompletionHandler:)` with that link (a Strait short link, or any
    /// link your app routes), instead of opening it. It routes like any link (`onLink`) and Strait records the
    /// app open with route `push`, joined to the link's tap. `launched`: the tap launched the app (it was closed).
    public func handlePushOpen(url: URL, launched: Bool = false) {
        handlePushOpen(urlString: url.absoluteString, launched: launched)
    }

    public func handlePushOpen(urlString: String, launched: Bool = false) {
        let appState = launched ? .closed : withLock { tracker.classify(config.now()) }
        handleUrl(urlString, appState: appState, firstLaunch: false, push: true, completion: nil)
    }

    /// Universal Link via `NSUserActivity`. Returns false when the activity
    /// isn't a web link (nothing to handle).
    @discardableResult
    public func handle(userActivity: NSUserActivity) -> Bool {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb,
              let url = userActivity.webpageURL else { return false }
        handle(url: url)
        return true
    }

    /// Feed app lifecycle changes (if `observeLifecycle` is off). `at` in ms; default now.
    public func onAppState(_ state: AppLifecycleState, at: Double? = nil) {
        let now = at ?? config.now()
        withLock { tracker.onState(state, now: now) }
        if state == .active {
            flush(completion: nil)
            checkReturn()
        }
    }

    /// Observe UIApplication notifications (called by `start` unless
    /// `observeLifecycle` is false). No-op without UIKit.
    public func observeAppLifecycle() {
        #if canImport(UIKit) && !os(watchOS)
        let nc = NotificationCenter.default
        let map: [(Notification.Name, AppLifecycleState)] = [
            (UIApplication.didBecomeActiveNotification, .active),
            (UIApplication.willResignActiveNotification, .inactive),
            (UIApplication.didEnterBackgroundNotification, .background),
        ]
        let added = map.map { name, state in
            nc.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in self?.onAppState(state) }
        }
        withLock {
            if observers.isEmpty { observers = added; return }
            added.forEach { nc.removeObserver($0) } // already observing
        }
        #endif
    }

    /// Stops observing the app lifecycle.
    public func stop() { removeObservers() }

    private func removeObservers() {
        let obs: [NSObjectProtocol] = withLock {
            let o = observers
            observers = []
            return o
        }
        obs.forEach { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: Subscriptions

    /// Every link event, including ones that happened before you subscribed.
    @discardableResult
    public func onLink(_ cb: @escaping (LinkEvent) -> Void) -> StraitSubscription {
        let (token, past): (Int, [LinkEvent]) = withLock {
            nextToken += 1
            listeners.append((nextToken, cb))
            return (nextToken, events)
        }
        if !past.isEmpty { deliver { past.forEach(cb) } }
        return StraitSubscription { [weak self] in
            self?.withLock { self?.listeners.removeAll { $0.0 == token } }
        }
    }

    /// A link needs a newer app (the minimum set on the dashboard Apps page): the link is not sent to `onLink`
    /// and this runs instead of the SDK's update sheet, for every such link. nil = the SDK's sheet (once per
    /// launch). The link is kept for a day and delivered on the first `start()` after the update (B30).
    public func onUpdateRequired(_ handler: ((AppUpdateInfo) -> Void)?) {
        withLock { updateHandler = handler }
    }

    /// A link just arrived and is being resolved (for a loading state).
    @discardableResult
    public func onLinkStart(_ cb: @escaping (LinkStart) -> Void) -> StraitSubscription {
        let token: Int = withLock {
            nextToken += 1
            startListeners.append((nextToken, cb))
            return nextToken
        }
        return StraitSubscription { [weak self] in
            self?.withLock { self?.startListeners.removeAll { $0.0 == token } }
        }
    }

    // MARK: Deferred / fingerprint / events

    /// Re-run the deferred check now (debugging); doesn't touch the once-per-install flag.
    public func checkDeferred(completion: ((LinkEvent) -> Void)? = nil) {
        runDeferred(record: false) { [self] e in deliver { completion?(e) } }
    }

    /// Send this app's fingerprint to the engine (debug comparison with the browser).
    /// nil on network failure.
    public func reportFingerprint(completion: (([String: Any]?) -> Void)? = nil) {
        var body = config.device().json
        body["publishableKey"] = config.publishableKey
        body["origin"] = "app"
        call("POST", "/v1/debug/fingerprint", body) { [self] r in
            let json = try? r.get().json
            deliver { completion?(json) }
        }
    }

    /// Engine's comparison of the app and browser fingerprints on this network.
    /// nil on network failure.
    public func compareFingerprint(completion: @escaping ([String: Any]?) -> Void) {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.~")
        let key = config.publishableKey.addingPercentEncoding(withAllowedCharacters: allowed) ?? ""
        call("GET", "/v1/debug/fingerprint?publishableKey=\(key)", nil) { [self] r in
            let json = try? r.get().json
            deliver { completion(json) }
        }
    }

    /// Conversion / revenue event. Completes with true when accepted now. Carries
    /// the tap id of the last attributed link open (≤7 days, contract B15)
    /// unless you pass `clickId` yourself. Pass your order id as `eventId`
    /// (1-64 of `A-Z a-z 0-9 _ . : -`): the engine stores each eventId once
    /// (else the SDK makes one). false = not accepted now; when the network or
    /// the server was the reason, the event is kept and sent later with the
    /// open reports (contract B13a).
    public func trackEvent(
        _ name: String,
        value: Double? = nil,
        currency: String? = nil,
        linkId: String? = nil,
        clickId: String? = nil,
        eventId: String? = nil,
        completion: ((Bool) -> Void)? = nil
    ) {
        guard isEnabled else { return deliver { completion?(false) } }
        let at = config.now()
        let stored: String? = locked(tapLock) { config.storage.getItem(Self.tapKey) }
        if staleTap(stored, now: at) { dropStaleTap(now: at) }
        let user = withLock { userId }
        // B13a: built once (tap id and user id chosen now), with an eventId so a retry is stored once.
        let event = QueuedEvent(
            at: Int64(at), event: name, platform: config.platform,
            eventId: eventId.flatMap { $0.isEmpty ? nil : $0 } ?? newEventId(at),
            value: value, currency: currency, linkId: linkId, clickId: eventClickId(stored, now: at, explicit: clickId),
            userId: user?.userId, userIdHashed: user?.userIdHashed
        )
        sendReport(.event(event)) { [self] status in
            if shouldRetryReport(status) { enqueue(.event(event)) } else { flush(completion: nil) } // the network works
            let ok = status.map { (200..<300).contains($0) } ?? false
            deliver { completion?(ok) }
        }
    }

    // MARK: Clipboard boost (B19)

    /// Whether the clipboard probably holds a web link, asked WITHOUT reading it
    /// (iOS shows no prompt). Use it to decide whether to show `StraitPasteButton`.
    public func handoffAvailable(completion: @escaping (Bool) -> Void) {
        config.pasteboard.hasProbableWebURL { [self] found in deliver { completion(found) } }
    }

    /// Claim a Strait handoff link the person pasted (e.g. with Apple's Paste
    /// button, which shows no prompt). Text that isn't a handoff link for this
    /// app's link hosts completes with `matched:false, reason:"not_handoff"` and
    /// sends nothing. The event also goes to `onLink`.
    public func claimHandoff(text: String?, completion: ((LinkEvent) -> Void)? = nil) {
        let t0 = config.now()
        let id = newOpenId(t0)
        announce(LinkStart(id: id, kind: .deferred, appState: .closed, rawUrl: nil, at: t0))
        guard let token = parseHandoffUrl(text, linkHosts: linkHosts) else {
            let e = emit(LinkEvent(
                id: id, kind: .deferred, route: .clipboard, appState: .closed, matched: false, reason: "not_handoff",
                rawUrl: nil, url: nil, path: nil, params: nil, linkId: nil, ms: config.now() - t0, at: t0
            ))
            return deliver { completion?(e) }
        }
        guard isEnabled else {
            let e = emit(LinkEvent(
                id: id, kind: .deferred, route: .clipboard, appState: .closed, matched: false, reason: "disabled",
                rawUrl: nil, url: nil, path: nil, params: nil, linkId: nil, ms: 0, at: t0
            ))
            return deliver { completion?(e) }
        }
        claim(token: token, id: id, t0: t0, install: false) { [self] outcome in
            let e: LinkEvent
            switch outcome {
            case let .matched(event): e = emit(event)
            case let .unmatched(reason):
                e = emit(LinkEvent(
                    id: id, kind: .deferred, route: .clipboard, appState: .closed, matched: false, reason: reason,
                    rawUrl: nil, url: nil, path: nil, params: nil, linkId: nil, ms: config.now() - t0, at: t0
                ))
            }
            deliver { completion?(e) }
        }
    }

    /// `claimHandoff(text:)` for the items a paste delivered (`UIPasteControl` /
    /// SwiftUI `PasteButton`): the first URL or text item is claimed.
    public func claimHandoff(itemProviders: [NSItemProvider], completion: ((LinkEvent) -> Void)? = nil) {
        guard let provider = itemProviders.first(where: { $0.canLoadObject(ofClass: URL.self) || $0.canLoadObject(ofClass: String.self) }) else {
            return claimHandoff(text: nil, completion: completion)
        }
        if provider.canLoadObject(ofClass: URL.self) {
            _ = provider.loadObject(ofClass: URL.self) { [self] url, _ in claimHandoff(text: url?.absoluteString, completion: completion) }
        } else {
            _ = provider.loadObject(ofClass: String.self) { [self] text, _ in claimHandoff(text: text, completion: completion) }
        }
    }

    private enum ClaimOutcome {
        case matched(LinkEvent)
        case unmatched(reason: String)
    }

    /// POST /v1/handoff/claim. `.unmatched("network")` = no answer, 429 or 5xx.
    /// The matched event is not emitted here; the caller emits it.
    /// `install`: the once-per-install check's claim, whose tap id becomes the install tap (B28).
    private func claim(token: String, id: String, t0: Double, install: Bool, completion: @escaping (ClaimOutcome) -> Void) {
        var body: [String: Any] = [
            "publishableKey": config.publishableKey, "token": token, "platform": "ios", "openId": id, "at": Int64(t0),
        ]
        addVersions(&body, appVersion: config.appVersion, sdkVersion: config.sdkVersion)
        call("POST", "/v1/handoff/claim", body) { [self] r in
            guard case let .success(res) = r, !shouldRetryReport(res.status) else {
                return completion(.unmatched(reason: "network"))
            }
            guard (res.json["matched"] as? Bool) == true else {
                return completion(.unmatched(reason: (res.json["reason"] as? String) ?? "no_match"))
            }
            noteTap(replyClickId(res.json["clickId"]), at: t0, install: install)
            let dest = destination(res.json["longUrl"] as? String)
            completion(.matched(LinkEvent(
                id: id, kind: .deferred, route: .clipboard, appState: .closed, matched: true, reason: nil,
                rawUrl: nil, url: dest.url, path: dest.path, params: dest.params, linkId: res.json["linkId"] as? String,
                ms: config.now() - t0, at: t0, referralCode: replyReferralCode(res.json["referralCode"]), match: replyMatch(res.json["match"])
            )))
        }
    }

    /// B19 steps 1–3 on the once-per-install check: detect (no prompt), read only
    /// when a URL is likely (prompt), parse. nil = no handoff token. `skip()`
    /// true after the detect (a link arrived meanwhile) = no read, no prompt.
    private func clipboardToken(skip: @escaping () -> Bool, completion: @escaping (String?) -> Void) {
        config.pasteboard.hasProbableWebURL { [self] likely in
            guard likely && !skip() else { return completion(nil) }
            completion(parseHandoffUrl(config.pasteboard.readString(), linkHosts: linkHosts))
        }
    }

    // MARK: Open reports (B14)

    /// Open reports and events saved while offline, waiting to be sent (debugging).
    public func pendingOpenReports(completion: @escaping (Int) -> Void) {
        serial { [self] done in
            let n = readQueue().count
            done()
            deliver { completion(n) }
        }
    }

    /// Send saved open reports and events now (also happens on start and whenever the app becomes active).
    public func flushOpenReports(completion: (() -> Void)? = nil) {
        flush { [self] in deliver { completion?() } }
    }

    // MARK: Internals

    /// F43-1: save the link the update gate withheld (the newest wins). Checked under the lock: nothing while off.
    private func keepUpdateLink(url: String, minVersion: String) {
        guard let value = keptUpdateLinkValue(url: url, at: config.now(), minVersion: minVersion) else { return }
        locked(updateLinkLock) { if isEnabled { config.storage.setItem(Self.updateLinkKey, value) } }
    }

    /// F43-1: the kept link when it is due now, after clearing it; clears an expired or invalid one. Nil while off.
    private func takeKeptUpdateLink() -> String? {
        locked(updateLinkLock) {
            guard isEnabled, let stored = config.storage.getItem(Self.updateLinkKey), !stored.isEmpty else { return nil }
            let now = config.now()
            let due = pendingUpdateLinkDue(stored, appVersion: config.appVersion, now: now)
            guard due != nil || keptUpdateLink(stored, now: now) == nil else { return nil }
            config.storage.setItem(Self.updateLinkKey, "")
            return (config.storage.getItem(Self.updateLinkKey) ?? "").isEmpty ? due : nil
        }
    }

    /// Remember the tap of an attributed open (B15), or forget the older one
    /// when this newer attributed open has no tap id the SDK knows. `install`: this open is the
    /// install's own first open; its tap id is also kept, once, as the install tap (B28).
    private func noteTap(_ clickId: String?, at: Double, install: Bool = false) {
        // Checked under the lock: a reply that lands after setEnabled(false) keeps no tap.
        locked(tapLock) {
            guard isEnabled else { return }
            config.storage.setItem(Self.tapKey, clickId.map { rememberTap($0, at: at) } ?? "")
            if install, let clickId = clickId, (config.storage.getItem(Self.installTapKey) ?? "").isEmpty {
                config.storage.setItem(Self.installTapKey, installTapValue(clickId, at: at))
            }
        }
    }

    /// B28: the day 1 / 7 / 30 "came back" note. The day is marked sent (and read back) under the tap
    /// lock before the note goes, so checks run one at a time and a failed write sends nothing; then
    /// it is reported like an open (saved and retried on no answer, 429 or 5xx). Nothing while off.
    private func checkReturn() {
        let now = config.now()
        let note: ReturnNote? = locked(tapLock) {
            guard isEnabled, let stored = config.storage.getItem(Self.installTapKey),
                  let note = returnNote(stored, now: now),
                  let obj = (try? JSONSerialization.jsonObject(with: Data(stored.utf8))) as? [String: Any],
                  let at = jsonNumber(obj["at"]) else { return nil }
            let sent = ((obj["sent"] as? [Any]) ?? []).compactMap { jsonNumber($0).flatMap { Int(exactly: $0) } }
            let marked = installTapValue(note.clickId, at: at, sent: sent + [note.day])
            config.storage.setItem(Self.installTapKey, marked)
            return config.storage.getItem(Self.installTapKey) == marked ? note : nil
        }
        guard let note = note else { return }
        report(.ret(ReturnReport(
            openId: note.openId, day: note.day, clickId: note.clickId, platform: config.platform, at: Int64(now),
            appVersion: wireVersion(config.appVersion), sdkVersion: wireVersion(config.sdkVersion) ?? Self.wireSdkVersion
        )))
    }

    /// B18: delete an expired remembered tap instead of only ignoring it. Re-read
    /// under the tap lock so a newer tap written meanwhile is never lost.
    private func dropStaleTap(now: Double) {
        locked(tapLock) {
            if staleTap(config.storage.getItem(Self.tapKey), now: now) { config.storage.setItem(Self.tapKey, "") }
        }
    }

    private func handleUrl(_ raw: String, appState: AppStateAtLink, firstLaunch: Bool, push: Bool = false, completion: ((LinkEvent) -> Void)?) {
        withLock { directArrived = true }
        // B32: an open from a push notification keeps the route `push` wherever the OS route would go.
        let linkRoute: LinkRoute = push ? .push : .appLink
        let t0 = config.now()
        let id = newOpenId(t0)
        let platform = config.platform
        let on = isEnabled
        announce(LinkStart(id: id, kind: .direct, appState: appState, rawUrl: raw, at: t0))
        let done = { [self] (route: LinkRoute, matched: Bool, reason: String?, dest: Destination, linkId: String?, reply: [String: Any]?) in
            let e = emit(LinkEvent(
                id: id, kind: .direct, route: route, appState: appState, matched: matched, reason: reason,
                rawUrl: raw, url: dest.url, path: dest.path, params: dest.params, linkId: linkId,
                ms: config.now() - t0, at: t0, appUpdate: replyAppUpdate(reply, os: "ios")
            ))
            completion?(e)
        }
        guard let c = classifyUrl(raw, linkHosts: linkHosts) else {
            return done(linkRoute, false, "invalid_url", .none, nil, nil)
        }
        // Opted out: ask only where the link goes (/v1/lookup records nothing). Key + host + path, no query;
        // no open report, no tap kept, no retry. An engine without it (404) or no network: "disabled".
        let lookupOnly = { [self] in
            let body: [String: Any] = ["publishableKey": config.publishableKey, "url": String(reportUrl(raw).prefix { $0 != "?" })]
            call("POST", "/v1/lookup", body, lookupOnly: true) { [self] r in
                guard case let .success(res) = r, res.ok else { return done(linkRoute, false, "disabled", .none, nil, nil) }
                let matched = (res.json["matched"] as? Bool) == true
                let reason = matched ? nil : (res.json["reason"] as? String) ?? "disabled"
                done(linkRoute, matched, reason, matched ? destination(res.json["longUrl"] as? String) : .none, res.json["linkId"] as? String, res.json)
            }
        }
        switch c {
        case let .destination(osRoute, url, path, params, clickId):
            let route = push ? .push : osRoute
            // Navigation never waits for the report (none while opted out).
            if on {
                if let clickId = clickId { noteTap(clickId, at: t0, install: firstLaunch) }
                withLock { lastLinkOpen = LinkOpenMark(openId: id, at: t0) }
                report(.open(OpenReport(
                    openId: id, kind: .direct, route: route, appState: appState, platform: platform, url: reportUrl(url),
                    clickId: clickId, linkId: nil, matched: true, reason: nil, firstLaunch: firstLaunch, at: t0,
                    appVersion: config.appVersion, sdkVersion: config.sdkVersion
                )))
            }
            done(route, true, nil, Destination(url: url, path: path, params: params), nil, nil)
        case .shortLink where !on:
            lookupOnly()
        case .shortLink:
            // The lookup is also the open report (openId); the engine says whether
            // it recorded it, and anything short of that is retried via /v1/open.
            // B18: only host + path (+ utm_source) leave the device or reach storage.
            let reported = reportUrl(raw)
            let base = OpenReport(
                openId: id, kind: .direct, route: linkRoute, appState: appState, platform: platform, url: reported,
                clickId: nil, linkId: nil, matched: false, reason: nil, firstLaunch: firstLaunch, at: t0,
                appVersion: config.appVersion, sdkVersion: config.sdkVersion
            )
            var body: [String: Any] = [
                "publishableKey": config.publishableKey, "url": reported, "platform": platform,
                "openId": id, "appState": appState.rawValue, "firstLaunch": firstLaunch, "at": Int64(t0),
            ]
            if push { body["route"] = LinkRoute.push.rawValue }
            if let dc = config.deviceClass { body["deviceClass"] = dc }
            addVersions(&body, appVersion: config.appVersion, sdkVersion: config.sdkVersion)
            withLock { lastLinkOpen = LinkOpenMark(openId: id, at: t0) }
            openSending(id)
            call("POST", "/v1/resolve", body) { [self] r in
                defer { openAnswered(id) }
                guard case let .success(res) = r else {
                    // Switched off while the resolve was out (F4): route the way an opted-out tap does.
                    if !isEnabled { return lookupOnly() }
                    var failed = base
                    failed.reason = "network"
                    enqueue(.open(failed))
                    return done(linkRoute, false, "network", .none, nil, nil)
                }
                let json = res.json
                let matched = (json["matched"] as? Bool) == true
                let reason = matched ? nil : (json["reason"] as? String) ?? (json["error"] as? String)
                let linkId = json["linkId"] as? String
                if matched { noteTap(replyClickId(json["clickId"]), at: t0, install: firstLaunch) }
                if (json["recorded"] as? Bool) != true {
                    var rep = base
                    rep.matched = matched
                    rep.reason = reason
                    rep.linkId = linkId
                    report(.open(rep))
                }
                done(linkRoute, matched, reason, matched ? destination(json["longUrl"] as? String) : .none, linkId, json)
            }
        }
    }

    /// The deferred check. `record` (the once-per-install run) sends the openId so
    /// the engine records this first open + install exactly once; the debug
    /// re-check sends record:false instead, so the engine adds no install.
    private func runDeferred(record: Bool, completion: @escaping (LinkEvent) -> Void) {
        let t0 = config.now()
        let id = newOpenId(t0)
        guard isEnabled else {
            return completion(LinkEvent(
                id: id, kind: .deferred, route: .fingerprint, appState: .closed, matched: false, reason: "disabled",
                rawUrl: nil, url: nil, path: nil, params: nil, linkId: nil, ms: 0, at: t0
            ))
        }
        // B6: a link that arrived before or while this once-per-install check ran is
        // what the person wants now. The check's answer (a match, no_match or
        // network) is returned but not delivered: it would pull the app off that
        // link's screen to a stale pre-install destination. The engine has still
        // counted (and attributed) the install. Nor is a start signal sent once a
        // link is here, since no event may follow it (a loading state would never end).
        let quiet = { [self] in record && withLock { directArrived } }
        if !quiet() { announce(LinkStart(id: id, kind: .deferred, appState: .closed, rawUrl: nil, at: t0)) }
        let done = { [self] (e: LinkEvent) -> LinkEvent in
            if quiet() { return e }
            if record && e.matched { withLock { lastLinkOpen = LinkOpenMark(openId: id, at: t0) } } // B29: the install's own link open
            return emit(e)
        }
        // B19: only the once-per-install check, only on iOS, and only when the
        // workspace turned the paste handoff on. That choice comes from the
        // engine's /v1/match reply on this launch; nothing is kept for later.
        let mayPaste = record && config.platform == "ios"
        // Device matching first (when the workspace has it on). The clipboard is
        // read only when it finds nothing, so a device match never triggers
        // iOS's paste prompt. Nor is it read once a link is here: the result
        // won't be delivered, so the prompt would be for nothing.
        signalMatch(record: record, id: id, t0: t0) { [self] matchEvent, pasteHandoff in
            // Nor once the app switched Strait off during the check (F7): no paste prompt for an opted-out person.
            let skip = { [self] in quiet() || !isEnabled }
            guard mayPaste && pasteHandoff && !matchEvent.matched && !skip() else { return completion(done(matchEvent)) }
            clipboardToken(skip: skip) { [self] token in
                guard let token = token else { return completion(done(matchEvent)) }
                // Same openId as the match, so the install is counted once.
                claim(token: token, id: id, t0: t0, install: true) { [self] outcome in
                    switch outcome {
                    case let .matched(e): completion(done(e))
                    case .unmatched(reason: "network"):
                        completion(done(LinkEvent(
                            id: id, kind: .deferred, route: .clipboard, appState: .closed, matched: false, reason: "network",
                            rawUrl: nil, url: nil, path: nil, params: nil, linkId: nil, ms: config.now() - t0, at: t0
                        )))
                    case .unmatched:
                        // Unknown, used or expired: report the device match result.
                        completion(done(matchEvent))
                    }
                }
            }
        }
    }

    /// The signal match (B8): POST /v1/match with the device fields. The event
    /// is NOT emitted here; `runDeferred` emits it (or the clipboard result).
    /// The second value is the workspace's live paste-handoff choice from this
    /// reply (B19); false when there was no usable answer.
    private func signalMatch(record: Bool, id: String, t0: Double, completion: @escaping (LinkEvent, Bool) -> Void) {
        var body = config.device().json
        body["publishableKey"] = config.publishableKey
        body["platform"] = config.platform
        if record {
            body["openId"] = id
            body["at"] = Int64(t0) // whole ms, like the other SDKs
            addVersions(&body, appVersion: config.appVersion, sdkVersion: config.sdkVersion)
            if let token = asaTokenField(config.asaToken()) { body["asaToken"] = token } // GAP-3: only with the install
        } else {
            body["record"] = false // read only: the engine adds no install, open or webhook
        }
        /// `settingsReply` carries the live install settings (the first answer); `r` the match.
        func finish(_ settingsReply: Result<Reply, Error>, _ r: Result<Reply, Error>) {
            // No answer, 429 or 5xx = try again next launch (reported as 'network').
            var matched = false, reason: String? = "network", dest = Destination.none, linkId: String?, referralCode: String?, match: MatchInfo?
            var appUpdate: AppUpdateRule?
            var pasteHandoff = false
            if case let .success(first) = settingsReply, !shouldRetryReport(first.status) {
                pasteHandoff = replyPasteHandoff(first.json)
                if let settings = replyInstallSettings(first.json, at: config.now()) { withLock { installSettings = settings } }
            }
            if case let .success(res) = r, !shouldRetryReport(res.status) {
                matched = (res.json["matched"] as? Bool) == true
                reason = matched ? nil : "no_match"
                dest = matched ? destination(res.json["longUrl"] as? String) : .none
                linkId = res.json["linkId"] as? String
                referralCode = matched ? replyReferralCode(res.json["referralCode"]) : nil
                match = matched ? replyMatch(res.json["match"]) : nil
                appUpdate = replyAppUpdate(res.json, os: "ios")
                if record && matched { noteTap(replyClickId(res.json["clickId"]), at: t0, install: true) }
            }
            completion(LinkEvent(
                id: id, kind: .deferred, route: .fingerprint, appState: .closed, matched: matched, reason: reason,
                rawUrl: nil, url: dest.url, path: dest.path, params: dest.params, linkId: linkId,
                ms: config.now() - t0, at: t0, referralCode: referralCode, match: match, appUpdate: appUpdate
            ), pasteHandoff)
        }
        call("POST", "/v1/match", body) { [self] first in
            // B24 (engine ADR 0101): asked over IPv6 and nothing found, the engine names its IPv4-only
            // URL; ask once more there (same openId, same fields). Only a match there replaces this answer.
            guard record, case let .success(res) = first, !shouldRetryReport(res.status),
                  (res.json["matched"] as? Bool) != true, let v4 = replyIpv4Match(res.json["ipv4Match"]) else {
                return finish(first, first)
            }
            // At most 10 s more (like the other SDKs' requests): most misses are organic installs.
            send("POST", v4, body, timeout: 10) { second in
                if case let .success(again) = second, !shouldRetryReport(again.status), (again.json["matched"] as? Bool) == true {
                    return finish(first, second)
                }
                finish(first, first)
            }
        }
    }

    /// Run queue operations one at a time (each calls `done` when finished),
    /// so a flush and a new report never overwrite each other's writes.
    private func serial(_ op: @escaping (@escaping () -> Void) -> Void) {
        let start: Bool = withLock {
            queueOps.append(op)
            if queueBusy { return false }
            queueBusy = true
            return true
        }
        if start { runNextOp() }
    }

    private func runNextOp() {
        let op: ((@escaping () -> Void) -> Void)? = withLock {
            if queueOps.isEmpty {
                queueBusy = false
                return nil
            }
            return queueOps.removeFirst()
        }
        op? { [self] in runNextOp() }
    }

    private func readQueue() -> [QueuedReport] {
        guard let raw = config.storage.getItem(Self.queueKey), let data = raw.data(using: .utf8) else { return [] }
        // B18: reports saved by an older SDK may hold a full URL; strip it here
        // so the next write leaves no query or fragment on the device.
        return ((try? JSONDecoder().decode([QueuedReport].self, from: data)) ?? []).map { entry in
            guard case var .open(r) = entry else { return entry }
            r.url = r.url.map(reportUrl)
            return .open(r)
        }
    }

    private func writeQueue(_ q: [QueuedReport]) {
        guard let data = try? JSONEncoder().encode(q), let raw = String(data: data, encoding: .utf8) else { return }
        config.storage.setItem(Self.queueKey, raw)
    }

    private func enqueue(_ report: QueuedReport) {
        serial { [self] done in
            if isEnabled { writeQueue(pruneOpenQueue(readQueue() + [report], now: config.now()) { Double($0.at) }) }
            done()
        }
    }

    /// POST /v1/open (or /v1/event for a saved event); completes with the HTTP
    /// status, or nil when there was no answer.
    private func sendReport(_ report: QueuedReport, completion: @escaping (Int?) -> Void) {
        guard let data = try? JSONEncoder().encode(report),
              var body = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return completion(400) // can't happen; never retry a report that can't be built
        }
        body["publishableKey"] = config.publishableKey
        let path: String
        switch report {
        case .open:
            path = "/v1/open"
            if let dc = config.deviceClass { body["deviceClass"] = dc }
        case .event:
            path = "/v1/event"
            body["type"] = nil
            body["at"] = nil
        case .ret:
            path = "/v1/open" // B28: the note only, no device class
            body["type"] = nil
        case .screen:
            path = "/v1/open" // B29: nothing but the note, no device class
            body["type"] = nil
        }
        call("POST", path, body) { [self] r in
            let res = try? r.get()
            // C1: a 429/5xx holds the saved queue (exponential, jittered, at least the Retry-After);
            // any other answer ends the hold. No answer adds none.
            if let res = res {
                withLock {
                    if shouldRetryReport(res.status) {
                        failures += 1
                        holdUntil = config.now() + Double(retryDelayMs(failures: failures, retryAfter: res.retryAfter, random: random()))
                    } else {
                        failures = 0
                        holdUntil = 0
                    }
                }
            }
            completion(res?.status)
        }
    }

    /// Report an open (or a B28 / B29 note) now; keep it for retry if it doesn't get through.
    private func report(_ rep: QueuedReport) {
        var openId: String?
        if case let .open(o) = rep { openId = o.openId }
        if let openId { openSending(openId) }
        sendReport(rep) { [self] status in
            if shouldRetryReport(status) { enqueue(rep) } else { flush(completion: nil) } // the network works
            if let openId { openAnswered(openId) }
        }
    }

    /// B29: the queue still holds the open with this openId.
    private func holdsOpen(_ q: [QueuedReport], _ openId: String) -> Bool {
        q.contains { if case let .open(r) = $0 { return r.openId == openId } else { return false } }
    }

    private func flush(completion: (() -> Void)?) {
        let start: Bool = withLock {
            if flushWaiters != nil {
                if let c = completion { flushWaiters?.append(c) }
                return false
            }
            flushWaiters = completion.map { [$0] } ?? []
            return true
        }
        guard start else { return }
        serial { [self] done in
            // C1: the server asked us to wait; or the app turned Strait off.
            let held = withLock { config.now() < holdUntil } || !isEnabled
            let queue = held ? [] : pruneOpenQueue(readQueue(), now: config.now()) { Double($0.at) }
            var keep: [QueuedReport] = []
            func next(_ i: Int) {
                guard i < queue.count else {
                    if !held { writeQueue(keep) }
                    let waiters: [() -> Void] = withLock {
                        let w = flushWaiters ?? []
                        flushWaiters = nil
                        return w
                    }
                    done()
                    waiters.forEach { $0() }
                    return
                }
                // B29: a screen note waits while its open is still queued.
                if case let .screen(n) = queue[i], holdsOpen(keep + queue[(i + 1)...], n.openId) {
                    keep.append(queue[i])
                    return next(i + 1)
                }
                sendReport(queue[i]) { status in
                    // Once one gets no answer, a 429 or a 5xx, keep it and the rest for later.
                    if shouldRetryReport(status) {
                        keep.append(contentsOf: queue[i...])
                        return next(queue.count)
                    }
                    next(i + 1)
                }
            }
            next(0)
        }
    }

    struct Reply {
        let ok: Bool
        let status: Int
        let json: [String: Any]
        let retryAfter: String?
    }

    /// JSON over the transport (bodies built with JSONSerialization — B11).
    /// Every engine call goes through here: while opted out nothing leaves the device, except
    /// `lookupOnly` (/v1/lookup: where a short link goes, recorded nowhere, engine ADR 0083; and B33's one
    /// `forget: true` that asks the engine to delete the push token as the person opts out).
    func call(_ method: String, _ path: String, _ body: [String: Any]?, lookupOnly: Bool = false, completion: @escaping (Result<Reply, Error>) -> Void) {
        guard lookupOnly || isEnabled else { return completion(.failure(StraitLinksError.disabled)) }
        guard let url = URL(string: base + path) else { return completion(.failure(StraitLinksError.badEndpoint)) }
        send(method, url, body, lookupOnly: lookupOnly, completion: completion)
    }

    /// One request to an absolute URL (the endpoint's, or the engine's IPv4-only one, B24).
    /// `timeout`: seconds, else the transport's default.
    private func send(_ method: String, _ url: URL, _ body: [String: Any]?, lookupOnly: Bool = false, timeout: TimeInterval? = nil,
                      completion: @escaping (Result<Reply, Error>) -> Void) {
        guard lookupOnly || isEnabled else { return completion(.failure(StraitLinksError.disabled)) }
        var req = URLRequest(url: url)
        if let timeout = timeout { req.timeoutInterval = timeout }
        req.httpMethod = method
        if let body = body {
            guard JSONSerialization.isValidJSONObject(body),
                  let data = try? JSONSerialization.data(withJSONObject: body) else {
                return completion(.failure(StraitLinksError.badBody))
            }
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = data
        }
        config.transport.send(req) { r in
            completion(r.map { res in
                let json = (try? JSONSerialization.jsonObject(with: res.data)) as? [String: Any] ?? [:]
                return Reply(ok: (200..<300).contains(res.status), status: res.status, json: json, retryAfter: res.retryAfter)
            })
        }
    }

    private func announce(_ s: LinkStart) {
        let cbs = withLock { startListeners.map { $0.1 } }
        deliver { cbs.forEach { $0(s) } }
    }

    private func emit(_ e: LinkEvent) -> LinkEvent {
        // J15: an app older than the workspace's minimum does not get the link; it is asked to update, once a launch.
        if e.matched, let rule = e.appUpdate, isTooOld(appVersion: config.appVersion, minVersion: rule.minVersion),
           let app = config.appVersion {
            let info = AppUpdateInfo(appVersion: app, minVersion: rule.minVersion, storeUrl: rule.storeUrl, url: e.rawUrl ?? e.url)
            let (first, hook): (Bool, ((AppUpdateInfo) -> Void)?) = withLock {
                defer { updatePrompted = true }
                return (!updatePrompted, updateHandler)
            }
            // L43-2: the hook runs for every withheld link; the SDK's own sheet once per launch.
            if let hook = hook { deliver { hook(info) } } else if first { UpdateSheet.show(info) }
            // F43-1: kept for a day, delivered on the first start() after the update.
            if let url = e.url { keepUpdateLink(url: url, minVersion: rule.minVersion) }
            return e
        }
        let cbs: [(LinkEvent) -> Void] = withLock {
            events.append(e)
            return listeners.map { $0.1 }
        }
        deliver { cbs.forEach { $0(e) } }
        return e
    }

    func deliver(_ block: @escaping () -> Void) {
        if let q = config.callbackQueue { q.async(execute: block) } else { block() }
    }

    private func withLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock(); defer { lock.unlock() }
        return try body()
    }
}

/// Runs `body` holding `lock` (NSLocking.withLock needs iOS 16 / macOS 13).
private func locked<T>(_ lock: NSLock, _ body: () throws -> T) rethrows -> T {
    lock.lock(); defer { lock.unlock() }
    return try body()
}

/// One app open as reported to POST /v1/open (contract B14); also the
/// stored shape in `strait.pendingOpens`.
struct OpenReport: Codable {
    var openId: String
    var kind: String
    var route: String
    var appState: String
    var platform: String
    var url: String?
    var clickId: String?
    var linkId: String?
    var matched: Bool
    var reason: String?
    var firstLaunch: Bool
    var at: Int64 // whole ms
    /// The app and SDK versions this open happened in (td2-23), kept with a saved report so a retry after an
    /// app update still says the old ones. nil in reports saved by an older SDK: they go out without them.
    var appVersion: String?
    var sdkVersion: String?

    init(
        openId: String, kind: LinkKind, route: LinkRoute, appState: AppStateAtLink, platform: String,
        url: String?, clickId: String?, linkId: String?, matched: Bool, reason: String?, firstLaunch: Bool, at: Double,
        appVersion: String?, sdkVersion: String? = nil
    ) {
        self.openId = openId
        self.kind = kind.rawValue
        self.route = route.rawValue
        self.appState = appState.rawValue
        self.platform = platform
        self.url = url
        self.clickId = clickId
        self.linkId = linkId
        self.matched = matched
        self.reason = reason
        self.firstLaunch = firstLaunch
        self.at = Int64(at)
        self.appVersion = wireVersion(appVersion)
        self.sdkVersion = wireVersion(sdkVersion) ?? StraitLinks.wireSdkVersion
    }
}

/// A conversion event saved for retry in `strait.pendingOpens` (contract B13a). Never holds
/// the publishable key; it is added at send time.
struct QueuedEvent: Codable {
    var type = "event"
    var at: Int64 // whole ms, when the app called trackEvent
    var event: String
    var platform: String
    var eventId: String
    var value: Double?
    var currency: String?
    var linkId: String?
    var clickId: String?
    /// B27: the `setUserId` value when the app called trackEvent (hashed when it was an email or phone).
    var userId: String?
    var userIdHashed: Bool?
}

/// B28: a "came back" note (day 1, 7 or 30 after the install), saved like an open report (no key).
struct ReturnReport: Codable {
    var type = "return"
    var openId: String
    var kind = "return"
    var day: Int
    var clickId: String
    var platform: String
    var at: Int64 // whole ms
    var appVersion: String?
    var sdkVersion: String?
}

/// B29: the screen the app showed for a link open, saved like an open report.
struct ScreenReport: Codable {
    var type = "screen"
    var openId: String
    var kind = "screen"
    var screen: String
    var platform: String
    var at: Int64 // whole ms, when the app called screenShown
    var appVersion: String?
    var sdkVersion: String?
}

/// One entry of `strait.pendingOpens`: an open report for /v1/open, (`"type":"event"`) an event for
/// /v1/event, (`"type":"return"`) a B28 note or (`"type":"screen"`) a B29 screen note for /v1/open.
enum QueuedReport: Codable {
    case open(OpenReport)
    case event(QueuedEvent)
    case ret(ReturnReport)
    case screen(ScreenReport)

    private enum Keys: String, CodingKey { case type }

    init(from decoder: Decoder) throws {
        let type = try decoder.container(keyedBy: Keys.self).decodeIfPresent(String.self, forKey: .type)
        switch type {
        case "event": self = .event(try QueuedEvent(from: decoder))
        case "return": self = .ret(try ReturnReport(from: decoder))
        case "screen": self = .screen(try ScreenReport(from: decoder))
        default: self = .open(try OpenReport(from: decoder))
        }
    }

    func encode(to encoder: Encoder) throws {
        switch self {
        case let .open(r): try r.encode(to: encoder)
        case let .event(e): try e.encode(to: encoder)
        case let .ret(n): try n.encode(to: encoder)
        case let .screen(n): try n.encode(to: encoder)
        }
    }

    var at: Int64 {
        switch self {
        case let .open(r): return r.at
        case let .event(e): return e.at
        case let .ret(n): return n.at
        case let .screen(n): return n.at
        }
    }
}

private struct Destination {
    var url: String?
    var path: String?
    var params: [String: String]?
    static let none = Destination()
}

private func destination(_ url: String?) -> Destination {
    guard let url = url else { return .none }
    guard let p = splitUrl(url) else { return Destination(url: url) }
    return Destination(url: url, path: p.path, params: p.params)
}

/// GAP-3: the AdServices token as sent (`asaToken`): 16 to 4096 characters of base64 text, else not sent.
func asaTokenField(_ token: String?) -> String? {
    guard let t = token, (16...4096).contains(t.count),
          t.unicodeScalars.allSatisfy({ CharacterSet.alphanumerics.contains($0) && $0.isASCII || "+/=_-".unicodeScalars.contains($0) }) else { return nil }
    return t
}
