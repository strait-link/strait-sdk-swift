import Foundation

/// Deferred-match result returned by `resolveDeferredLink`.
public struct MatchResult: Decodable, Equatable {
    public let matched: Bool
    public let longUrl: String?
    public let linkId: String?
    public let matchMethod: String
    /// When matched and the tap carried a referral code (preview, contract B21).
    public var referralCode: String? = nil

    public static let none = MatchResult(matched: false, longUrl: nil, linkId: nil, matchMethod: "none")
}

public struct StraitConfig {
    /// Workspace publishable key (`st_pub_live_…` / `st_pub_test_…`) from
    /// Dashboard → Get started. Safe to ship in apps; never use your secret
    /// key (`st_live_…`) here.
    public let publishableKey: String
    public let endpoint: String
    /// Sent as `appVersion` with the match (see `StraitLinksConfig.appVersion`). Default: `currentAppVersion()`.
    public let appVersion: String?
    /// Same as `StraitLinksConfig.waitForConsent`: true = no call until an answer is stored with `setEnabled`.
    public let waitForConsent: Bool
    public init(publishableKey: String, endpoint: String, appVersion: String? = currentAppVersion(),
                waitForConsent: Bool = false) {
        self.publishableKey = publishableKey
        self.endpoint = endpoint
        self.appVersion = appVersion
        self.waitForConsent = waitForConsent
    }
}

public enum Strait {
    /// Call once on first launch. Asks Strait whether this device recently
    /// clicked a link, and returns the deferred destination. Never throws —
    /// returns `.none` on any error. The server adds the observed IP.
    /// `storage`: the one `StraitLinks` uses (same default), so its opt-out switch
    /// (`setEnabled(false)`, kept as `strait.enabled`) is honoured: while off this
    /// sends nothing (no install) and returns `.none`, as it does with `waitForConsent` before an answer.
    public static func resolveDeferredLink(
        _ config: StraitConfig,
        session: URLSession = .shared,
        storage: StraitStorage = UserDefaultsStorage()
    ) async -> MatchResult {
        guard StraitLinks.enabled(storage, waitForConsent: config.waitForConsent) else { return .none } // off (ADR 0001)
        let device = collectDevice()
        let base = config.endpoint.hasSuffix("/") ? String(config.endpoint.dropLast()) : config.endpoint
        guard let url = URL(string: "\(base)/v1/match") else { return .none }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body = device.json
        body["publishableKey"] = config.publishableKey
        body["platform"] = "ios"
        addVersions(&body, appVersion: config.appVersion)
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        do {
            let (data, resp) = try await session.data(for: req)
            guard let http = resp as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return .none
            }
            return (try? JSONDecoder().decode(MatchResult.self, from: data)) ?? .none
        } catch {
            return .none
        }
    }
}

/// Coarse device fields sent for the deferred match (the server adds the IP).
public struct DeviceFields: Equatable {
    public let screenWidth: Int
    public let pixelRatio: Double
    public let language: String
    public let timezone: String

    public init(screenWidth: Int, pixelRatio: Double, language: String, timezone: String) {
        self.screenWidth = screenWidth
        self.pixelRatio = pixelRatio
        self.language = language
        self.timezone = timezone
    }

    var json: [String: Any] {
        ["screenWidth": screenWidth, "pixelRatio": pixelRatio, "language": language, "timezone": timezone]
    }
}

/// This device's fields. `screenWidth` is `portraitScreenWidth` of the logical
/// bounds (the shorter side, whatever the orientation), so it equals what Safari
/// reports at the tap (B2, B17).
public func collectDevice() -> DeviceFields {
    #if canImport(UIKit) && !os(watchOS)
    let screen = UIScreen.main
    let width = portraitScreenWidth(Double(screen.bounds.width), Double(screen.bounds.height))
    let scale = Double(screen.scale)
    #else
    let width = 0
    let scale = 1.0
    #endif
    let lang = Locale.preferredLanguages.first ?? "en"
    let tz = TimeZone.current.identifier
    return DeviceFields(screenWidth: width, pixelRatio: scale, language: lang, timezone: tz)
}

/// This device's class for the engine: "tablet" on an iPad, "phone" on an iPhone, else nil.
/// `UIDevice.model` names the hardware, so an iPhone-only app on an iPad still says "iPad".
public func currentDeviceClass() -> String? {
    #if canImport(UIKit) && !os(watchOS) && !os(tvOS) && !targetEnvironment(macCatalyst)
    let model = Thread.isMainThread ? UIDevice.current.model : DispatchQueue.main.sync { UIDevice.current.model }
    var onMac = false
    if #available(iOS 14.0, *) { onMac = ProcessInfo.processInfo.isiOSAppOnMac }
    return deviceClassFor(model: model, onMac: onMac)
    #else
    return nil
    #endif
}

/// The host app's version (`CFBundleShortVersionString` in its Info.plist), or nil. The default
/// `StraitLinksConfig.appVersion`.
public func currentAppVersion() -> String? { appVersion(info: Bundle.main.infoDictionary) }

func appVersion(info: [String: Any]?) -> String? { info?["CFBundleShortVersionString"] as? String }

/// A version as the engine takes it (1-64 printable ASCII): trimmed and capped at 64 characters; nil
/// when empty or holding anything else (the engine would drop it anyway).
func wireVersion(_ v: String?) -> String? {
    guard let t = v?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty,
          t.unicodeScalars.allSatisfy({ (0x20...0x7E).contains($0.value) }) else { return nil }
    return String(t.prefix(64))
}

/// td2-23: `appVersion` + `sdkVersion` on a body that records an app open or install (not /v1/lookup or
/// /v1/event), so support can tell which app and SDK version a customer runs.
/// `sdkVersion`: a wrapper's own name/version (B25, `StraitLinksConfig.sdkVersion`), else this SDK's `ios/<version>`.
func addVersions(_ body: inout [String: Any], appVersion: String?, sdkVersion: String? = nil) {
    if let v = wireVersion(appVersion) { body["appVersion"] = v }
    body["sdkVersion"] = wireVersion(sdkVersion) ?? StraitLinks.wireSdkVersion
}

/// "iPad" -> tablet, "iPhone" / "iPod touch" -> phone; an iOS app running on a Mac -> nil.
func deviceClassFor(model: String, onMac: Bool) -> String? {
    if onMac { return nil }
    if model.hasPrefix("iPad") { return "tablet" }
    if model.hasPrefix("iPhone") || model.hasPrefix("iPod") { return "phone" }
    return nil
}

#if canImport(UIKit)
import UIKit
#endif
