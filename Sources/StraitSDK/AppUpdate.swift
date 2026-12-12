import Foundation
#if os(iOS)
import UIKit
#endif

// J15 "please update the app" (engine ADR 0240). The workspace sets a minimum app version per OS on the
// dashboard Apps page; the engine sends it as `appUpdate` on /v1/resolve, /v1/lookup and /v1/match. An app
// older than that does not get the link (it would land on the wrong page): `onUpdateRequired` runs instead,
// or, when the app set none, the SDK shows a small sheet that opens the App Store (at most once per launch).
// The hook runs for every such link (L43-2). The link is kept for a day and delivered after the update (B30).

/// What `onUpdateRequired` gets when a link needs a newer app.
public struct AppUpdateInfo: Equatable {
    /// The running app's version (`CFBundleShortVersionString`).
    public let appVersion: String
    /// The lowest version the workspace set on the dashboard Apps page.
    public let minVersion: String
    /// The app's App Store page, when the workspace gave its App Store ID.
    public let storeUrl: String?
    /// The link that was not opened.
    public let url: String?
}

/// The engine's `appUpdate.<os>`.
struct AppUpdateRule: Equatable {
    let minVersion: String
    let storeUrl: String?
}

func replyAppUpdate(_ json: [String: Any]?, os: String) -> AppUpdateRule? {
    guard let rule = (json?["appUpdate"] as? [String: Any])?[os] as? [String: Any],
          let min = rule["minVersion"] as? String else { return nil }
    return AppUpdateRule(minVersion: min, storeUrl: rule["storeUrl"] as? String)
}

/// The leading numeric part (`^\d+(\.\d+)*`) as integers; nil when there is none.
private func versionSegments(_ v: String) -> [Int]? {
    let t = v.trimmingCharacters(in: .whitespaces)
    var parts: [Int] = []
    for piece in t.split(separator: ".", omittingEmptySubsequences: false) {
        let digits = piece.prefix { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty, let n = Int(digits) else { return parts.isEmpty ? nil : parts }
        parts.append(n)
        if digits.count < piece.count { break } // "1-beta": the numeric part ends here
    }
    return parts.isEmpty ? nil : parts
}

/// -1, 0 or 1 comparing the leading numeric parts segment by segment (missing = 0); nil when either has none.
func compareVersions(_ a: String, _ b: String) -> Int? {
    guard let x = versionSegments(a), let y = versionSegments(b) else { return nil }
    for i in 0..<max(x.count, y.count) {
        let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
        if l != r { return l < r ? -1 : 1 }
    }
    return 0
}

/// True only when both versions parse and the app's is lower. Unknown = never too old.
func isTooOld(appVersion: String?, minVersion: String) -> Bool {
    guard let app = appVersion else { return false }
    return compareVersions(app, minVersion) == -1
}

/// F43-1 (contract B30): a link withheld by the update gate is kept this long (`strait.pendingUpdateLink`).
let UPDATE_LINK_TTL_MS: Double = 86_400_000

/// The kept link to deliver on this start, or nil. `stored` = `{"url","at","minVersion"}` as saved by the gate:
/// due when it parses, `url` is a non-empty string, `at` is a finite number, `0 <= now - at < UPDATE_LINK_TTL_MS`,
/// and `appVersion` is at least `minVersion` by the gate's own compare (`compareVersions`).
func pendingUpdateLinkDue(_ stored: String?, appVersion: String?, now: Double) -> String? {
    guard let kept = keptUpdateLink(stored, now: now), let min = kept.minVersion, let app = appVersion,
          let cmp = compareVersions(app, min), cmp >= 0 else { return nil }
    return kept.url
}

/// The kept link when it is valid and inside its day (still too old or not); else nil (clear it).
func keptUpdateLink(_ stored: String?, now: Double) -> (url: String, minVersion: String?)? {
    guard let data = stored?.data(using: .utf8),
          let v = (try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed)) as? [String: Any],
          let url = v["url"] as? String, !url.isEmpty,
          let n = v["at"] as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
    let at = n.doubleValue
    guard at.isFinite else { return nil }
    let age = now - at
    return age >= 0 && age < UPDATE_LINK_TTL_MS ? (url, v["minVersion"] as? String) : nil
}

/// The value saved as `strait.pendingUpdateLink`.
func keptUpdateLinkValue(url: String, at: Double, minVersion: String) -> String? {
    let v: [String: Any] = ["url": url, "at": Int64(at), "minVersion": minVersion]
    return (try? JSONSerialization.data(withJSONObject: v, options: .sortedKeys)).flatMap { String(data: $0, encoding: .utf8) }
}

/// The default prompt: the J15 sheet. iOS only, main actor.
enum UpdateSheet {
    static func show(_ info: AppUpdateInfo) {
        #if os(iOS)
        guard let store = info.storeUrl.flatMap(URL.init(string:)) else {
            print("[Strait] This link needs app version \(info.minVersion) or newer (this is \(info.appVersion)). No App Store ID on the dashboard Apps page, so no update sheet was shown.")
            return
        }
        Task { @MainActor in present(store) }
        #endif
    }

    #if os(iOS)
    @MainActor private static func present(_ store: URL) {
        let window = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows).first { $0.isKeyWindow }
        guard var top = window?.rootViewController else { return }
        while let next = top.presentedViewController { top = next }
        let sheet = UpdateSheetController(store: store)
        if #available(iOS 15.0, *), let s = sheet.sheetPresentationController {
            s.detents = [.medium()]
            s.prefersGrabberVisible = true
        }
        top.present(sheet, animated: true)
    }
    #endif
}

#if os(iOS)
@MainActor
final class UpdateSheetController: UIViewController {
    private let store: URL
    init(store: URL) {
        self.store = store
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { nil }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        let info = Bundle.main.infoDictionary
        let name = (info?["CFBundleDisplayName"] as? String) ?? (info?["CFBundleName"] as? String)

        let title = UILabel()
        title.text = "Update the app to see this"
        title.font = .preferredFont(forTextStyle: .title2)
        title.adjustsFontForContentSizeCategory = true
        title.numberOfLines = 0
        title.textAlignment = .center
        let line = UILabel()
        line.text = name.map { "This page needs a newer \($0) app. It takes about a minute." }
            ?? "This page needs a newer version of this app. It takes about a minute."
        line.font = .preferredFont(forTextStyle: .body)
        line.adjustsFontForContentSizeCategory = true
        line.textColor = .secondaryLabel
        line.numberOfLines = 0
        line.textAlignment = .center

        let update = UIButton(type: .system)
        update.setTitle("Update in the App Store", for: .normal)
        update.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        update.backgroundColor = .systemBlue
        update.setTitleColor(.white, for: .normal)
        update.layer.cornerRadius = 12
        update.heightAnchor.constraint(greaterThanOrEqualToConstant: 50).isActive = true
        update.addTarget(self, action: #selector(openStore), for: .touchUpInside)
        let notNow = UIButton(type: .system)
        notNow.setTitle("Not now", for: .normal)
        notNow.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        notNow.addTarget(self, action: #selector(close), for: .touchUpInside)

        var rows: [UIView] = [title, line, update, notNow]
        if let icon = appIcon() {
            let image = UIImageView(image: icon)
            image.layer.cornerRadius = 14
            image.clipsToBounds = true
            image.widthAnchor.constraint(equalToConstant: 64).isActive = true
            image.heightAnchor.constraint(equalToConstant: 64).isActive = true
            rows.insert(image, at: 0)
        }
        let stack = UIStackView(arrangedSubviews: rows)
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 12
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let g = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: g.topAnchor, constant: 28),
            stack.leadingAnchor.constraint(equalTo: g.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: g.trailingAnchor, constant: -24),
            update.widthAnchor.constraint(equalTo: stack.widthAnchor),
            title.widthAnchor.constraint(equalTo: stack.widthAnchor),
            line.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
    }

    /// The app's own icon (the last of `CFBundleIcons` primary files), when the bundle names one.
    private func appIcon() -> UIImage? {
        let icons = (Bundle.main.infoDictionary?["CFBundleIcons"] as? [String: Any])?["CFBundlePrimaryIcon"] as? [String: Any]
        return (icons?["CFBundleIconFiles"] as? [String])?.last.flatMap { UIImage(named: $0) }
    }

    @objc private func openStore() {
        UIApplication.shared.open(store)
        dismiss(animated: true)
    }

    @objc private func close() { dismiss(animated: true) }
}
#endif
