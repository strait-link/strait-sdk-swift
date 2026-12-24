<!-- Header: the same in every Strait SDK README (design system v5). -->
<p align="center">
  <a href="https://straitlink.in">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset=".github/assets/strait-lockup-dark.svg">
      <img src=".github/assets/strait-lockup.svg" alt="Strait" width="160" height="53">
    </picture>
  </a>
</p>

<h1 align="center">Strait SDK for iOS</h1>

<p align="center"><strong>Straight to the screen. On the record.</strong><br>
A tap opens the exact screen, and every link open and install is recorded in your Strait dashboard.</p>

<p align="center">
  <a href="https://github.com/strait-link/strait-sdk-swift/tags"><img alt="Latest version" src="https://img.shields.io/github/v/tag/strait-link/strait-sdk-swift?sort=semver&label=version&style=flat-square&labelColor=0F0D0A&color=423B33"></a>
  <a href="https://straitlink.in/platform-status/"><img alt="SDK: Live" src="https://img.shields.io/badge/SDK-live-423B33?style=flat-square&labelColor=0F0D0A"></a>
  <a href="https://straitlink.in/iphone-status/"><img alt="iPhone links: live · install matching: live, off by default" src="https://img.shields.io/badge/iPhone%20links-live%20%C2%B7%20install%20matching%3A%20live%2C%20off%20by%20default-423B33?style=flat-square&labelColor=0F0D0A"></a>
  <a href="https://github.com/strait-link/strait-sdk-swift/actions/workflows/ci.yml"><img alt="CI" src="https://img.shields.io/github/actions/workflow/status/strait-link/strait-sdk-swift/ci.yml?branch=main&label=CI&style=flat-square&labelColor=0F0D0A"></a>
  <a href="LICENSE"><img alt="Licence: MIT" src="https://img.shields.io/badge/licence-MIT-423B33?style=flat-square&labelColor=0F0D0A"></a>
</p>

<p align="center">
  <a href="https://straitlink.in/docs/sdks/ios/">Docs</a> ·
  <a href="https://straitlink.in/platform-status/">Platform status</a> ·
  <a href="CHANGELOG.md">Changelog</a> ·
  <a href="#docs-and-support">Talk to the Strait team</a>
</p>

`StraitSDK` (iOS / Swift)

Deferred deep linking for native iOS: the user taps your link, installs, and
lands on the right screen. On iPhone, **you choose the method** in your developer page →
Health: **device matching**, **paste handoff** (the
clipboard), both, or neither; device matching is off by default for new
workspaces. The SDK reads your choice from Strait on the first
launch, so changing it needs no app update. Navigating, not
tracking: the signals route one tap and are never used to build profiles. How it works and what it uses: [How iPhone install matching works](https://straitlink.in/docs/iphone-install-matching/).

Part of [Strait](https://straitlink.in). The match signature is a Swift port kept in lockstep with
the server and every other SDK via shared golden vectors
(run by `swift test` in CI). 32-bit hash overflow is matched with `Int32` + `&*`.

> Verified by CI (`swift test` on macOS) against the golden vectors, on iPhone and iPad
> simulators (Universal Links, custom scheme, deferred first open), and on a real iPhone 16 Pro
> (iOS 26, 21 Oct 2026): Universal Links open the app on the link's screen with the app open, in
> the background and closed. Install matching (deferred first open) passed a 200-tap run on a real
> iPhone 13 (iOS 26.1) on 22 Dec 2026. The scripted real-device proof is in
> [`Examples/StraitReference`](Examples/StraitReference/README.md).

## Guided setup

There's no `strait init` for Xcode projects yet. For a guided setup, follow the 6-step [iPhone quickstart](https://straitlink.in/docs/quick-start/iphone/) (about 15 minutes, with a tap test). Or let your AI coding tool do it: connect the [Strait MCP server](https://straitlink.in/docs/mcp/) and run its `get_started` prompt with platform `ios`; it pastes the exact setup from the docs. Then check that your link domain lists your app:

```sh
npx @straitlink/cli doctor --host <your-handle>.strait.link --ios <your.bundle.id>
```

## Quick start (60 seconds)

**1. Install.** In Xcode, **File → Add Package Dependencies…**, paste `https://github.com/strait-link/strait-sdk-swift` and add the `StraitSDK` product.

**2. Check your key and a link.** In **Dashboard → Links**, make a link with the path `summer` and the destination `https://shop.example.com/product/42`. Then ask Strait about it the way this SDK will:

```sh
curl -s https://<your-handle>.strait.link/v1/resolve -H 'Content-Type: application/json' \
  -d '{"publishableKey":"st_pub_live_…","url":"https://<your-handle>.strait.link/summer","platform":"ios"}'
```

**You should see:** `{"matched":true,"longUrl":"https://shop.example.com/product/42",…}`. The key comes from **your developer page → Keys** and is safe in apps. `"reason":"not_found"` means the key is from another workspace or the path is wrong. The check counts as one tap in **Dashboard → Analytics**.

**3. Wire it.** Create one `StraitLinks` at launch as in [Use](#use--straitlinks-direct--deferred-links-analytics), with your key and link address. The [iPhone quickstart](https://straitlink.in/docs/quick-start/iphone/) adds Associated Domains and a tap test with what the app should print.

## Platform features

| Feature | Status | Notes |
|---|---|---|
| Direct links: Universal Links and custom schemes | ● Live | Tested on a real iPhone (iOS 26), 21 Oct 2026: app open, in the background and closed. |
| iPhone install matching (deferred links) | ● Live, off by default | Proven on a real iPhone (iPhone 13, iOS 26.1) on 22 Dec 2026, and on iPhone simulators. Off until the workspace owner switches it on in your developer page → Health: device matching, paste handoff, both or neither, read from Strait at runtime. iPhone matches are labelled Estimated. Where it stands: [iPhone status](https://straitlink.in/iphone-status/). |
| Paste button (`StraitPasteButton`, iOS 16+) | Opt-in | Used only when paste handoff is on. Apple's system Paste control in Strait colours; the tap is the consent, so no paste prompt. |
| Store sheet: the App Store inside your app | New | Keeps the deep link through the install. Needs your app's App Store ID; our own real-iPhone run waits on our App Store listing. |
| Swift Package Manager | ● Live | From this repo's version tags. |

● Live · ◐ Beta · ○ Planned · – Not yet · Opt-in: off until you switch it on · New: released, still young. The same words as the [platform status](https://straitlink.in/platform-status/) page.

## Install

Swift Package Manager:

<!-- brand:install -->
Xcode: **File → Add Package Dependencies…** and paste the repo URL, or in `Package.swift`:

```swift
.package(url: "https://github.com/strait-link/strait-sdk-swift", from: "0.11.10")
// target dependency: .product(name: "StraitSDK", package: "strait-sdk-swift")
```
<!-- /brand:install -->

## Use — `StraitLinks` (direct + deferred links, analytics)

Create one client at launch and keep it for the app's lifetime.

```swift
import StraitSDK

let strait = StraitLinks(StraitLinksConfig(
    publishableKey: "st_pub_live_…",
    endpoint: "https://<your-handle>.strait.link",
    linkHosts: ["links.yourbrand.com"]   // extra short-link domains (custom domains, coming soon): URLs or bare hosts
))

strait.onLinkStart { start in showOpeningLink(start.id) }   // loading state
strait.onLink { event in                                    // replays past events
    guard event.matched, let path = event.path else { return }
    router.open(path, params: event.params ?? [:])
}
```

**Swift 6.** A new Xcode 26 app builds this as written: its target sets *Default Actor Isolation* to
`MainActor`, so the global `strait` belongs to the main actor. A target in Swift 6 language mode without that
setting (an older project moved to Swift 6, or a Swift package) stops with "let 'strait' is not
concurrency-safe because non-'Sendable' type 'StraitLinks' may have shared mutable state". Put it on the
main actor yourself, where your app delegate and scene delegate already run:

```swift
@MainActor let strait = StraitLinks(StraitLinksConfig(
    publishableKey: "st_pub_live_…",
    endpoint: "https://<your-handle>.strait.link"
))
```

Checked with Xcode 26.6 (Swift 6.3) for the iOS Simulator, both settings (10 Dec 2026).

### UIKit with scenes (SceneDelegate)

```swift
func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
    // The link that launched the app from closed (Universal Link or custom scheme).
    let launchURL = options.userActivities.first(where: { $0.activityType == NSUserActivityTypeBrowsingWeb })?.webpageURL
        ?? options.urlContexts.first?.url
    strait.start(initialURL: launchURL)       // with no launch URL, also runs the deferred check (once per install)
}

func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
    strait.handle(userActivity: userActivity)  // Universal Link while running
}

func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
    URLContexts.forEach { strait.handle(url: $0.url) }   // yourapp://… browser hand-off
}
```

Without scenes, do the same from `application(_:didFinishLaunchingWithOptions:)`
(`launchOptions?[.url]`), `application(_:continue:restorationHandler:)` and
`application(_:open:options:)`.

### SwiftUI

```swift
@main struct ShopApp: App {
    init() { strait.start() }
    var body: some Scene {
        WindowGroup {
            ContentView()
                .onOpenURL { strait.handle(url: $0) }
                .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { strait.handle(userActivity: $0) }
        }
    }
}
```

SwiftUI delivers the cold-launch URL through `onOpenURL` too, so it is labelled
by app state rather than `closed`; if you need `closed` (and the first-launch
deferred skip), adopt a `UIApplicationDelegateAdaptor`/scene delegate and pass
the launch URL to `start(initialURL:)`.

### What Strait records automatically (no extra code)

Every time a link opens the app, the SDK reports it once (contract B14):

| How the app opened | Reported via | Joined to |
|---|---|---|
| Universal Link tapped in WhatsApp, Gmail, Messages… | `/v1/resolve` (the lookup is the report) | the link; also counted as a tap |
| Browser handed off to the app (`yourapp://…`) | `/v1/open` | the exact tap (`strait_click`, removed before your app sees the URL) |
| First open after an App Store install | `/v1/match` | the matched tap |
| Your own https links | `/v1/open` | the URL's host + path (plus `utm_source`, for the channel); query and fragment never leave the device (B18) |

Each of these reports also carries your app's version (`CFBundleShortVersionString`, override with `StraitLinksConfig.appVersion`) and the SDK's version (`StraitLinks.sdkVersion`), so support can see which version a person runs; events and the opt-out `/v1/lookup` don't.

**"Came back" notes (contract B28).** So the dashboard can show whether the people a campaign brought came back
(D1 / D7 / D30), the SDK sends at most three tiny notes per install, ever: the first time the app starts or comes to
the front on day 1, day 7 and day 30 after the install. Each note carries only the install's tap id (Strait's own
random id for the tap that brought the install, which the SDK already keeps, as `strait.installTap`), the day number,
the platform and the app / SDK version. No device id, no user id, no URL. Installs that no Strait link brought send
nothing. Nothing is sent while switched off, and `setEnabled(false)` deletes the stored install tap, so that install
never sends a note again.

Reports that can't be sent (offline, server busy) are saved in `storage`
(`strait.pendingOpens`) and retried on the next `start`, whenever the app
becomes active, and after any report that gets through, for up to 7 days
(max 100). When the server is busy (429 or 5xx) the SDK waits before sending
the saved ones again: 15–30 s, doubling each time in a row up to 1 hour, and at
least as long as the server's `Retry-After`. The engine de-duplicates by open id (`LinkEvent.id`), so nothing is
counted twice. Navigation never waits for a report. The first launch of an
install is marked as such, so dashboards can tell **new users** (installed and
opened) from **existing users** (already had the app). The deferred check is
only marked done once the server answered, so an offline first launch is
retried on the next launch.

```swift
strait.pendingOpenReports { count in }   // saved reports waiting to be sent (debugging)
strait.flushOpenReports { }              // send them now
```

### Confirm the screen a link opened

Strait can see that your app received a link, but not which screen your router then showed. Tell it, on the
screen you opened for the link, within 30 seconds of the open:

```swift
strait.onLink { e in
    if e.path?.hasPrefix("/p/") == true { router.show(.product(slug: String(e.path!.dropFirst(3)))) }
}

// in the product screen
.onAppear { strait.screenShown("ProductScreen") }   // UIKit: viewDidAppear
```

The SDK attaches the name to the last link open it reported (a direct link or a matched install) and sends it
once (contract B29): a second call for the same open, a call more than 30 s later, or a call with no link open
sends nothing. A name is 1 to 64 characters of letters, digits and `_ . : / -` (no spaces, nothing else, not
trimmed); any other name sends nothing. Offline or busy, it is saved and retried like an open report, and it
waits behind its open when that open is still queued offline or still being sent (never sent ahead of it). Nothing
while Strait is switched off or waiting for consent. The dashboard then shows the open reached that screen,
not only the app.

### When the app is too old for a link

On the dashboard Apps page, your developer can set the lowest iPhone app version that opens your links (and the
App Store ID). When someone taps a link in an older version, the SDK does not send that link to `onLink` (the
old app would show the wrong page). It asks them to update instead (the SDK's sheet at most once per app launch;
your own `onUpdateRequired` runs for every such link).

By default the SDK shows a small sheet over your app: "Update the app to see this", a button "Update in the App
Store" (opens your App Store page) and "Not now". With no App Store ID set there is no sheet, only a line in the
Xcode console. To show your own screen instead:

```swift
strait.onUpdateRequired { info in
    // info.appVersion, info.minVersion, info.storeUrl (nil without an App Store ID), info.url (the link)
    router.show(.updateApp(storeUrl: info.storeUrl))
}
```

The SDK compares the numbers at the start of each version (`3.9` is older than `3.10`, `4` equals `4.0.0`).
If your version has no number at the start, the link opens as usual.

**Strait keeps the link for a day.** The SDK saves the link it held back on the device (the newest one wins). When
the person updates and opens the app within 24 hours, `start()` sends that link to `onLink` once, like any link
open, so the app opens right on the page they tapped. A link older than 24 hours is dropped; if the app is still too
old, the link waits. Nothing is saved while Strait is switched off or waiting for consent, and `setEnabled(false)`
deletes it (contract B30).

### Lifecycle and storage

- `start` observes `UIApplication` didBecomeActive / willResignActive /
  didEnterBackground to label links `background` vs `foreground`. Set
  `observeLifecycle: false` and call `strait.onAppState(.active | .inactive | .background)`
  to feed it yourself. `stop()` removes the observers.
- The once-per-install flag `strait.deferredChecked` and the pending open
  reports `strait.pendingOpens` live in `UserDefaults.standard` by default;
  pass any `StraitStorage` to change that.
- Reinstalls and restored phones (`installTime`, contract B6a): an iPhone
  restored from an iCloud or Finder backup brings `UserDefaults` back, flag
  included, so without this a reinstall from a link would skip its deferred
  link and go uncounted. The SDK stores the install time as
  `strait.installTime` next to the flag and runs the check again when it
  changed. It works with no app change: the default `installTime` is the
  creation time of an empty marker file `Application Support/Strait/install-time`
  in a folder excluded from backup (iOS has no install-time API), so a restored
  phone has no marker and gets a new time, while an app update keeps it. An app
  updated from an older SDK adopts the time without a new check. Pass
  `installTime: { nil }` for the flag alone, or your own `() -> Double?`
  (epoch ms). The privacy manifest declares the file timestamp API (C617.1).
- `transport:` (a `StraitTransport`, default `URLSession.shared`), `now:` and
  `device:` are injectable for tests. Callbacks run on the main queue
  (`callbackQueue: nil` runs them on whatever thread finished the work).

### Analytics + fingerprint check

```swift
strait.trackEvent("purchase", value: 49.99, currency: "USD", linkId: event.linkId, eventId: order.id) { ok in }
// eventId is your id for the conversion (your order id; 1-64 of A-Z a-z 0-9 _ . : -):
// Strait stores each one once, so a retry or a second report of the same order never
// counts twice. Left out, the SDK makes one. An event that can't be sent (offline,
// server busy) is kept with the saved open reports and sent later, for up to 7 days;
// `ok` is then false (contract B13a). Refunds are not supported yet.
// Revenue you must trust (billing, payouts) belongs on your server with the secret
// key: the app's publishable key is public, so anyone who can guess an order id could
// send it first.
// The event carries the tap id of the last attributed link open for 7 days, so
// revenue lands on that tap's channel / A/B variant (contracts B15/B16): a
// browser hand-off, or the engine's reply to a Universal Link or a deferred
// match. A newer open replaces the older tap. Pass `clickId:` to set it yourself.
strait.reportFingerprint { json in }   // POST /v1/debug/fingerprint, origin "app"
strait.compareFingerprint { json in }  // engine's app-vs-browser comparison
strait.checkDeferred { event in }      // re-run the deferred check (debugging)
```

### Opens from push notifications (`handlePushOpen`, contract B32)

Put a Strait link in your push payload (for example `"strait_link": "https://<your-handle>.strait.link/cart?utm_source=push"`)
and, when the person taps the notification, hand that link to Strait instead of opening it yourself:

```swift
func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                            withCompletionHandler completionHandler: @escaping () -> Void) {
    if let link = response.notification.request.content.userInfo["strait_link"] as? String {
        strait.handlePushOpen(urlString: link, launched: !appWasRunning) // your own flag, set once the first scene is active
    }
    completionHandler()
}
```

It routes like any link (your `onLink` callback gets it, with `route == .push`), and Strait records the app open as a
push open joined to the link's tap, so push campaigns show up in your dashboard next to every other link, and later
`trackEvent` revenue joins that tap. `launched: true` says the tap launched the app (it was closed). Any push provider works (APNs, FCM, OneSignal): only
the link matters. Call it for the notification's link only, not `handle(url:)` as well, or the open counts twice.
Nothing is sent while switched off (the link still routes). `LinkRoute` gains `.push`: an exhaustive `switch` on it
needs that case.

### Your user on events (`setUserId`)

```swift
strait.setUserId(user.id)   // after your sign-in, and when the app starts with a user already signed in
strait.setUserId(nil)       // on sign-out
```

Later `trackEvent` calls carry this id to your `app.event` webhook (`userId`, `userIdHashed`), so you can
join Strait's tap, link and campaign to your own users and see which campaigns bring paying ones
(contract B27). It is kept in memory only, never logged, ignored while `setEnabled(false)` (which also
clears it), and not sent with app opens or installs. An event saved offline keeps the id it was tracked
with, on the device, until it is sent (up to 7 days; deleted on opt-out).

Emails and phone numbers never leave the phone: an id with `@` is sent as the SHA-256 hex of its
lower-cased form (letter by letter: `İ` → `i̇`, `Σ` → `σ`; ADR 0011); a phone number (8-15 digits with any spaces, dashes, dots, brackets or slashes, an optional
`+`, `00` or `tel:`; Indian, Arabic and full-width digits too) as the SHA-256 hex of `+` and its digits when
written with `+` or `00`, else of its digits, with `userIdHashed: true` (CryptoKit, part of iOS; shared-spec ADR
0010). To join, hash your own value the same way (`sha256("priya@example.com")`, `sha256("+919876543210")` for a
number stored in E.164). A plain numeric id of 8-15 digits is hashed
too; prefix it (`u_12345678`) to keep it readable. Ids longer than 128 characters (UTF-16 units) or
holding control characters are not sent (and clear the previous one). Anyone with your publishable key
can send any `userId`, so treat it as a claim, like revenue sent from the app.

### iPhone: you choose the deferred-link method

your developer page → **Health** has two switches. You make the choice,
and it applies at runtime: on the first launch the SDK asks Strait
(`POST /v1/match`, whose reply carries `ios: {deviceMatching, pasteHandoff}`) and
does what that reply says. Nothing is baked into your app build and the SDK never
stores the choice, so a change reaches apps already in the App Store on their
next first launch (within about 30 seconds), with no release.

| Device matching | Paste handoff | What happens on the first launch |
|---|---|---|
| off | off | No deferred link on iPhone. The install is still counted; the app opens on its home screen. |
| on | off | Device matching only. The clipboard is never touched. |
| off | on | Paste handoff only. If the clipboard holds your one-time link, the SDK claims it (iOS shows "Allow Paste"). |
| on | on | Device matching first. Only if it finds nothing does the SDK try the paste handoff. |

**New workspaces start with both off** (device matching off by default since
10 Oct 2026). Existing workspaces keep the values they had.

#### Device matching

The server compares the tap with the first launch using the IP address (stored
only as a keyed hash), its network block and provider, screen size, language,
time zone and iOS version. It is navigating, not tracking: the signals are used
only to open the right screen in your app, one tap gives at most one match, and
nothing is used for profiles or advertising. A tap can be matched for **1 hour**;
the server's nightly cleanup erases its signals once that hour is a day old, so
they are gone **within about 2 days of the tap** (at most 49 hours). Device
matching never touches the clipboard.

**Apple policy note:** Apple's rules say apps may not fingerprint devices, even
with tracking permission, and some App Review teams treat device matching as
fingerprinting. Whether to take that risk is your decision; paste handoff alone
avoids it. When device matching is off, Strait stores no device signals at the
tap and erases the ones already stored for the workspace. Android installs keep
using the Play Install Referrer either way.

#### Paste handoff (contract B19)

With paste handoff on, the "Get the app" button on your iPhone link page also
copies a one-time Strait link (`https://<your-handle>.strait.link/h/<token>`,
single use, 24 hours). No app code is needed beyond the usual setup:

```swift
let strait = StraitLinks(StraitLinksConfig(
    publishableKey: "st_pub_live_…",
    endpoint: "https://<your-handle>.strait.link"
))
```

On the first launch only, when Strait's reply says paste handoff is on and device
matching found nothing (or is off), the SDK asks iOS whether the clipboard
probably holds a web link (`UIPasteboard.detectPatterns`, iOS 15+, **no prompt**;
on older iOS the clipboard is never read). Only if
it does, it reads the clipboard, and **iOS shows its "Allow Paste" prompt** at
that moment. If the person allows it and the text is a Strait handoff link for
your link hosts, the SDK claims it (`POST /v1/handoff/claim`) and you get the
exact destination (`route: .clipboard`). Anything else (no link, another site's
link, a used or expired token, "Don't Allow") keeps the device match result. Both
attempts share one `openId`, so one install is one event. Only the token is ever
sent, never other clipboard text. If Strait can't be reached, the clipboard is
left alone and the whole check runs again on the next launch.

`clipboardBoost` in `StraitLinksConfig` is **deprecated and ignored**: the
dashboard switch decides. Existing code that sets it still compiles.

**No prompt at all:** show Apple's Paste button instead. iOS shows no prompt
because the person's tap is the consent (iOS 16+):

```swift
// UIKit
if #available(iOS 16.0, *) {
    let button = StraitPasteButton(straitLinks: strait)
    button.onResult = { event in /* event.matched, event.url */ }
    view.addSubview(button)
}

// SwiftUI
PasteButton(payloadType: URL.self) { urls in
    strait.claimHandoff(text: urls.first?.absoluteString)
}
```

`strait.handoffAvailable { likely in }` tells you (no prompt) whether a web link
is on the clipboard, so you can decide whether to show the button.

The Paste button works whatever the switches say: it claims whatever the person
pastes, whenever they tap it.

**How it looks.** `StraitPasteButton` draws Apple's Paste control in the Strait design
system (v5): the orange fill `#FF6A13` with ink text `#0F0D0A` (6.8:1, WCAG AA) in light and
dark, 8 pt corners, icon and label, and at least 44 pt tall. It has no animation of its own.
To match your app instead, pass a configuration:

```swift
let config = UIPasteControl.Configuration()
config.baseBackgroundColor = .label           // your colours
config.baseForegroundColor = .systemBackground
let button = StraitPasteButton(straitLinks: strait, configuration: config)
// StraitPasteButton.straitConfiguration() is the default
```

| Light | Dark |
|---|---|
| ![Paste button, light](.github/assets/paste-button-light.png) | ![Paste button, dark](.github/assets/paste-button-dark.png) |

### Store sheet (new)

When a user taps **Install** for one of your other apps (a sibling, partner or
"lite" app), show the App Store *inside your app* and keep the deep link for the
app being installed.

```swift
strait.openStoreSheet(
    url: "https://<handle>.strait.link/promo",
    options: StoreSheetOptions(style: .productPage), // or .overlay (SKOverlay, iOS 14+)
    presenter: SystemStoreSheetPresenter(from: viewController)
) { result in
    // result.opened, result.method ("product_page" | "overlay" | "none"), result.reason
}
```

What it does:

1. `POST /v1/store-sheet` records the tap (`sent_to = store_sheet`, not billed
   while the store sheet is new) and returns the App Store id and the link's campaign, sent
   as the `ct` campaign token.
2. Unless the workspace turned iPhone install matching off, it saves this
   device's match fields for that tap (`POST /v1/match-save`). The installed
   app's normal deferred check finds it. iPhone matching is live, off until the owner switches it on, and an Estimated match.
3. With `copyHandoffLink: true` and the workspace's paste handoff on, it also
   copies the one-time handoff link; the installed app claims it for an exact
   match. Off by default, because it replaces what the
   user had copied.
4. It shows `SKStoreProductViewController` (the full product page as a sheet)
   or `SKOverlay`. Pass `providerToken` / `customProductPageId` if you use them.

It works only where your app is the host. A link tapped inside another
company's app can't open a store sheet there. Offline, pass `appStoreId` to
still show the store (the deep link is not kept then, `reason = "offline"`).

### Showing the live choice (settings or debug screens)

```swift
if let s = strait.lastInstallSettings {   // from the latest /v1/match reply, nil before one
    print(s.summary)                       // "Device matching only", "Paste handoff only", …
    print(s.deviceMatching, s.pasteHandoff)
}
strait.checkDeferred { _ in /* re-asks Strait (adds no installs); lastInstallSettings updates */ }
```

It is for display only: the SDK acts on each reply as it arrives and never stores
the choice. An engine older than the runtime-choice release sends no `ios` object,
so it stays nil.

### App Clip handoff (optional, new: not yet tried on a device)

If your app ships an App Clip, a link on your link host can open the App Clip with
the exact URL. Save it in an App Group both targets share; the full app's first
launch takes it once and opens it, an exact deferred deep link with no device
matching and no clipboard:

```swift
// App Clip
.onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { activity in
    if let url = activity.webpageURL, let group = StraitAppClip.storage(appGroup: "group.com.yourco.app") {
        StraitAppClip.saveInvocation(url, storage: group)
    }
}

// Full app, before start
let clipURL = StraitAppClip.storage(appGroup: "group.com.yourco.app")
    .flatMap { StraitAppClip.takeInvocation(storage: $0) }
strait.start(initialURL: clipURL)   // nil = the normal deferred check
```

Both targets need the same App Groups capability; the App Clip needs
`appclips:<your host>` in Associated Domains, and its bundle ID
(`<app bundle ID>.Clip`) saved in step 2 of your developer page, so
your link host's `apple-app-site-association` lists it under `appclips`. A saved
link is usable for 7 days and handed over once.

### Real iPhone checklist

1. Xcode → Signing & Capabilities: your team; **Associated Domains** →
   `applinks:<handle>.strait.link`; your custom scheme under URL Types.
2. Step 2 of your developer page: the same Apple Team ID (10
   characters, Membership details on developer.apple.com) and bundle ID.
3. `curl -sD - https://<handle>.strait.link/.well-known/apple-app-site-association`
   answers `200`, `application/json`, no redirect, with `appIDs: ["TEAMID.bundle"]`.
   Apple's copy: `https://app-site-association.cdn-apple.com/a/v1/<handle>.strait.link`.
4. Install on the phone (Developer Mode on). Tap a link from Notes or Messages:
   a typed URL or a link on the same host never opens the app.
5. During development add `applinks:<host>?mode=developer` and turn on Settings →
   Developer → Associated Domains Development to skip Apple's CDN cache.

[`Examples/StraitReference`](Examples/StraitReference/README.md) does all of this
with one script (`scripts/set-team.sh TEAMID BUNDLE_PREFIX`) and proves it with an
XCUITest on a connected iPhone (`scripts/device-proof.sh`).

### Check your setup (doctor)

In a debug build, ask the SDK whether this app is set up for its link domain. One GET of
`{endpoint}/.well-known/apple-app-site-association`; it never throws, never runs by itself, prints
each finding and completes on `callbackQueue` (contract B23).

```swift
#if DEBUG
strait.doctor { report in            // bundleId defaults to Bundle.main.bundleIdentifier
    report.findings.forEach { print($0.severity, $0.id, $0.title, $0.fix) }
}
#endif
```

**You should see** (Xcode console):

```
[Strait doctor] ok: Publishable key is set
[Strait doctor] ok: <handle>.strait.link lists TEAMID.com.yourapp
```

An `error` line carries its fix, e.g. `<handle>.strait.link doesn't list com.yourapp. Add
com.yourapp in step 2 of your developer page or Settings › Your app and website (listed now: …)`. `report.ok` is false when any finding is
an `error`. iOS can't read its Team ID, so check that the Team ID in the `lists` line is yours.
The ids and wording are the same in every Strait SDK; `doctorFindings(...)` is the pure check behind it.

### Old Firebase page.link links (contract B22)

Moving off Firebase Dynamic Links? Google shuts Firebase Dynamic Links down on 11 January 2027
([Google's FAQ](https://firebase.google.com/support/dynamic-links-faq)), so export your links with Google Takeout
before then. People who already have your app may keep opening it from old `<x>.page.link` links for as long as
Google serves page.link's `apple-app-site-association` (nobody but Google controls page.link, and it promises nothing after
that date):

1. Keep `applinks:<x>.page.link` in your app's Associated Domains in your next build.
2. Add the host: `StraitLinksConfig(…, linkHosts: ["<x>.page.link"])`.
3. Import your old links in the dashboard (Import → Firebase); each keeps its old host and code.

A page.link short link (`https://<x>.page.link/aBcD`) is then looked up like any Strait short link; a long link
(`https://<x>.page.link/?link=https://…`) opens its `link=` destination on the device, with no network call.
People without your app still land on whatever Google serves. Covered by unit tests only; **not yet tested on
a real iPhone**.

### `LinkEvent`

`id` · `kind` (`direct` / `deferred`) · `route` (`app_link`, `custom_scheme`,
`fingerprint`, `clipboard`) · `appState` (`closed`, `background`, `foreground`) · `matched` ·
`reason` (`not_found`, `expired`, `not_live`, `password_protected`, `no_match`, `network`,
`invalid_url`, `not_handoff`, `handoff_unknown`, `handoff_used`, `handoff_expired`) · `rawUrl` · `url` · `path` · `params` · `linkId` · `ms` · `at` · `referralCode` (deferred links only: the referral code the tap carried, when the engine sends one; referrals are a preview and not switched on yet, contract B21; grant rewards from your server via the `referral.converted` webhook).
`match` (matched deferred links only): why the install was attributed, e.g. `method: "fingerprint", confidence: "probable"`
(`clipboard` is `exact`); nil when not matched.
`id` is the open id Strait records the open under (`o_<base36 ms>_<12 chars>`).
A `LinkStart` with the same `id` fires first, before any network call.

## User consent / opt-out

If your app asks for consent first (for example under India's DPDP Act or a GDPR consent flow in the EU), create the client with `waitForConsent: true` and call `strait.setEnabled(true)` when the person agrees (contract B31):

```swift
let strait = StraitLinks(StraitLinksConfig(publishableKey: key, endpoint: endpoint, waitForConsent: true))
strait.start(initialURL: launchURL)                        // nothing about the device is sent yet
onConsentAnswer { agreed in strait.setEnabled(agreed) }    // your consent screen; kept across launches
```

Until the answer, the SDK behaves exactly as switched off (below), and the first-launch install check waits: `setEnabled(true)` runs it then, so a person who agrees on the first screen still gets the deferred link. The answer is stored, so later launches start with it, and `setEnabled(false)` records a refusal or a withdrawal. Without `waitForConsent` the SDK starts on, and you can call `strait.setEnabled(false)` yourself; while off Strait sends no open reports or events, does no install matching, and deletes reports waiting on the device (and the install tap behind the day 1 / 7 / 30 "came back" notes, which then never resume). The choice is kept across launches; `setEnabled(true)` turns it back on (default: on) and `isEnabled` reads it.
Links that carry their own destination still open your screens. A Strait short link is looked up through the engine's `/v1/lookup`, which records nothing (no tap, no open, no tap id), so it still opens the right screen; only if that lookup fails (offline) does it come back `matched: false, reason: "disabled"`. Whether you need consent, and for what, is a question for your own legal advice.
The legacy `Strait.resolveDeferredLink` honours the same switch: it reads it from the same storage (default `UserDefaults.standard`; pass `storage:` if you give `StraitLinks` another one), and while off it sends nothing (no install) and returns `.none`.

## Uninstall tracking (off by default)

Strait can tell you which installs were removed, per link and campaign, through the `app.uninstalled` webhook. It is off until a workspace owner or admin turns it on with your APNs auth key (`PUT /v1/uninstall-tracking`: the `.p8` key, key id, team id, bundle id). Then register for remote notifications every launch (silent pushes need no permission prompt) and pass the device token:

```swift
// application(_:didFinishLaunchingWithOptions:)
UIApplication.shared.registerForRemoteNotifications()

func application(_ app: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
    strait.setPushToken(deviceToken)
}

func application(_ app: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any],
                 fetchCompletionHandler done: @escaping (UIBackgroundFetchResult) -> Void) {
    if StraitLinks.isUninstallCheck(userInfo) { return done(.noData) } // Strait's daily silent check
    // your own pushes
}
```

The app needs the Push Notifications capability (Background Modes > Remote notifications is optional). The SDK sends the token at most once a day (or when it changes) with the install's tap, never while opted out; `setEnabled(false)` asks Strait to forget it. Strait then sends one background push a day (`content-available` only, nothing shown); when Apple answers that the app is gone, the webhook goes out. Expect a delay of one to several days.

## iPhone ad measurement: SKAdNetwork / AdAttributionKit

If you run paid ads on iPhone (Meta, Google, TikTok, Apple Search Ads), set Apple's conversion value as people do things in your app. One call picks the right Apple API for the iOS version (AdAttributionKit on iOS 17.4+ and SKAdNetwork on 14.0+; both on 17.4+, as Apple asks):

```swift
StraitLinks.updateConversionValue(0, coarse: .low)                        // first launch: starts the window
StraitLinks.updateConversionValue(42, coarse: .high, lockWindow: true)    // first purchase: lock it, postback goes sooner
```

`fine` is 0 to 63; `coarse` is what Apple reports when the campaign is too small for the fine value. Nothing is sent to Strait by this call (Apple keeps the value in its signed postback, and ignores the call when no ad led to the install). To see the winning postbacks in Strait, add both keys to your app's Info.plist with the value `https://strait.link`: `NSAdvertisingAttributionReportEndpoint` (SKAdNetwork) and `AttributionCopyEndpoint` (under `AdAttributionKit`). Strait checks Apple's signature, files them under the workspace whose App Store id matches the app (set it in Apps settings) and sends them to your `ad.postback` webhook.

## Behaviours (shared-spec/SDK-CONTRACT.md)

| # | Status |
|---|---|
| B1 publishableKey in every body | ✓ (`/v1/match`, `/v1/resolve`, `/v1/open`, `/v1/event`, `/v1/debug/fingerprint`; GET compare sends it as a query param) |
| B2 `screenWidth` rounded like Safari's `screen.width` (`browserScreenWidth`, applied by `portraitScreenWidth`, see B17) | ✓ |
| B3 short links on link hosts → `POST /v1/resolve {publishableKey,url,platform:'ios'}` | ✓ (hosts via `normalizeLinkHosts`) |
| B4 custom scheme / https classification (`classifyUrl`), `strait_click` removed (`takeClickId`) | ✓ |
| B5 app-state labels (`AppStateTracker`, 2000/1000 ms) | ✓ |
| B6 deferred once per install, skipped-but-marked when launched by a link; marked only once the engine answered | ✓ |
| B6a reinstall-safe first open: `strait.installTime` + `firstLaunchState`; default `installTime` = backup-excluded marker file | ✓ |
| B7 Android Play Install Referrer | n/a on iOS (`parseStraitLink` / `parseStraitClick` are ported for parity) |
| B8 iOS deferred `POST /v1/match` with device fields + `openId`, `at` | ✓ |
| B9 one event type, replay, start signal | ✓ |
| B10 never throws; network → `matched:false, reason:'network'` | ✓ |
| B11 JSON via `JSONSerialization` | ✓ |
| B12 `splitUrl` without `URLComponents` | ✓ |
| B13 `trackEvent`, `reportFingerprint`, `compareFingerprint` | ✓ |
| B13a `trackEvent(eventId:)` (else `newEventId`); offline / 429 / 5xx events saved in `strait.pendingOpens` and flushed to `/v1/event` | ✓ |
| B14 every open reported once; offline reports queued and retried | ✓ (`pendingOpenReports`, `flushOpenReports`) |
| B15 conversion events carry the tap id of the last attributed open (7 days; `clickId:` overrides) | ✓ (`strait.lastTap`) |
| B16 every attributed open supplies the tap id (`/v1/resolve` and `/v1/match` reply `clickId`, `replyClickId`) | ✓ |
| B17 `screenWidth` is the portrait width: `portraitScreenWidth(bounds.width, bounds.height)` in any orientation | ✓ |
| B18 reported/queued URLs stripped to host + path (+ `utm_source`) via `reportUrl`; expired remembered taps deleted (`staleTap`) | ✓ |
| B19 paste handoff: chosen in the dashboard and read from the `/v1/match` reply (`ios.pasteHandoff`) at runtime; `clipboardBoost` deprecated, `detectPatterns` first (no prompt), read only when a URL is likely, `parseHandoffUrl`, `POST /v1/handoff/claim`; `claimHandoff(text:)` + `StraitPasteButton` | ✓ |
| B22 old Firebase `*.page.link` links: short link → `/v1/resolve` (engine matches the old host + code); long link `/?link=<url>` → the `link` value is the destination, read on the device, no lookup (`pageLinkLongLink`, vectors v8) | ✓ |
| B27 `setUserId(_:)`: `userId` + `userIdHashed` (`userIdField`, vectors v14) on later `/v1/event` bodies only; memory only; emails/phones SHA-256 hashed on the device; cleared by `setEnabled(false)` | ✓ |
| B28 "came back" notes: install tap `strait.installTap` kept once by the install's first open (cleared at a first launch and by `setEnabled(false)`); on start and on becoming active `returnNote` (vectors v17) → day marked sent, then `POST /v1/open {kind:"return", day, clickId, openId:"r<day>-<tap id>"}`, queued like an open | ✓ (from 0.11.9) |
| B29 `screenShown(_:)`: one `/v1/open {kind: "screen", screen, openId}` note for the last direct or matched deferred open, within 30 s (`screenNote`, vectors v18); memory only; queued like an open; nothing while off | ✓ |
| B23 `doctor()` setup check: one GET of the AASA, then `doctorFindings` (key, endpoint, host, bundle ID; ids and wording from shared-spec ADR 0002) | ✓ (B1–B6a, B8–B19, B22, B23) |

Both `test-vectors.json` (signature) and `conformance-vectors.json` (pure
helpers) run under `swift test` in CI.

## Deferred match only (legacy, still supported)

```swift
let result = await Strait.resolveDeferredLink(
    StraitConfig(publishableKey: "st_pub_live_…", endpoint: "https://<your-handle>.strait.link")
)
if result.matched, let url = result.longUrl {
    // route to url
}
```

**Publishable key:** Your developer page → Keys → Your app key (`st_pub_live_…`).
It's safe to include in your app. Never put your secret key (`st_live_…`) in an app.

Collects only coarse device fields (screen width, scale, language, timezone);
the **server** adds the observed IP and computes the match signature.

## Size and speed

Measured 25 Oct 2026 on 0.9.5.

| What | Size or time | How it was measured |
|---|---|---|
| In your app | about 282 KB added to a stripped arm64 iOS binary (174 KB of it machine code), no dependencies. The App Store compresses and thins it further | a minimal app that calls `StraitLinks`, `swiftc -O -wmo`, `-dead_strip`, with and without the SDK |
| Start-up on the main thread | 0.02 ms for `StraitLinks(config)` + under 0.3 ms for `start()`. 0.9.4 took 0.80 ms in `StraitLinks(config)`, nearly all of it the first `NSRegularExpression` loading ICU | XCTest, release build, macOS arm64, a fresh process each run, median of 7 |

## Example app

[`Examples/StraitReference`](Examples/StraitReference/README.md) is a small iOS app built on this
package from this repo (`../..`): Universal Links, the `straitref://` fallback, the store sheet,
the Paste button and the live iPhone-install settings. CI builds it on every pull request. To build
it yourself (needs Xcode and [XcodeGen](https://github.com/yonaskolb/XcodeGen), no Apple account):

```sh
cd Examples/StraitReference
scripts/generate.sh        # project.yml -> StraitReference.xcodeproj
xcodebuild build -project StraitReference.xcodeproj -scheme StraitReference \
  -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO
```

To run it on a simulator or an iPhone, open `StraitReference.xcodeproj` in Xcode. Signing,
your link host and your publishable key are set up in its [README](Examples/StraitReference/README.md).

## Docs and support

- **Docs:** [straitlink.in/docs/sdks/ios/](https://straitlink.in/docs/sdks/ios/) · [platform status](https://straitlink.in/platform-status/) · [troubleshooting](https://straitlink.in/docs/troubleshooting/)
- **Talk to the Strait team:** [support@straitlink.in](mailto:support@straitlink.in) (replies within 1 working day, IST) or call +91 81218 61890.
- **Bugs and feature requests:** [open an issue](https://github.com/strait-link/strait-sdk-swift/issues) on this repo.
- **Security:** never in a public issue. Write to security@straitlink.in (see [SECURITY.md](SECURITY.md)).
