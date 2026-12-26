# AGENTS.md: Strait iOS SDK (StraitSDK, Swift Package)

Instructions for AI coding agents (Claude Code, Cursor, Codex, Copilot…) that add this SDK to an app or work on
this repo. Humans: see README.md.

Swift Package for iPhone and iPad apps. iPhone links (Universal Links) are **live**, tested on a real iPhone. iPhone install matching (deferred deep links on iOS) is **live** (proven on a real iPhone, 22 Dec 2026) and **off by default**: the workspace owner switches it on in the dashboard. It is an Estimated match: say so to the user. Status: https://straitlink.in/iphone-status/ (never quote a match rate).

## Install

Swift Package Manager: `https://github.com/strait-link/strait-sdk-swift`, version 0.11.10 or later.

```swift
.package(url: "https://github.com/strait-link/strait-sdk-swift", from: "0.11.10")
// target dependency: .product(name: "StraitSDK", package: "strait-sdk-swift")
```

Xcode: Signing & Capabilities → Associated Domains → `applinks:<handle>.strait.link`, and the custom scheme under
Info → URL Types. The Apple Team ID and bundle ID must be saved in Dashboard → Settings.

## Keys (the rule agents get wrong most)

- **Publishable key** `st_pub_live_…` (your developer page → Keys): goes in the app. It is the only key this SDK takes (`publishableKey`).
- **Secret key** `st_live_…` (developer page → Keys): server only. Never put it in an app: anyone can extract it and change your links.
- Never commit either key's real value to this repo, tests or examples. Use placeholders like `st_pub_live_…`.

## Receive links: the one pattern

```swift
import StraitSDK

let links = StraitLinks(StraitLinksConfig(
    publishableKey: "st_pub_live_…",     // never the secret key
    endpoint: "https://hilltop.strait.link"  // the workspace's link domain ("Hilltop Shoes" is a made-up shop)
))
links.onLink { event in                  // replays past events
    guard event.matched, let path = event.path else { return }
    router.open(path, params: event.params ?? [:])
}
```

- Scenes: `links.start(initialURL:)` in `scene(_:willConnectTo:options:)` with the launch URL,
  `links.handle(userActivity:)` in `scene(_:continue:)`, `links.handle(url:)` in `scene(_:openURLContexts:)`.
- SwiftUI: `init() { links.start() }`, then `.onOpenURL { links.handle(url: $0) }` and
  `.onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { links.handle(userActivity: $0) }`.
- Your user: `links.setUserId(user.id)` after sign-in, `links.setUserId(nil)` on sign-out; later events carry it to the `app.event` webhook (emails and phone numbers are hashed on the device, contract B27).

## Stop and ask the human

These steps need a person; you can't do them from code. Ask, then continue:

- **Sign-up and keys:** create the workspace at https://app.straitlink.in and copy the publishable key
  (`st_pub_live_…`). There is no sign-up API.
- **Dashboard settings:** the Apple Team ID, bundle ID and custom scheme go in Dashboard → Settings (there is no
  settings API yet). Ask for the values, or ask the human to save them.
- **Xcode signing:** the Associated Domains capability needs the human's Apple developer account.
- **A real iPhone:** only a person can tap a link on a device. iPhone install matching is off by default, so tell them
  the workspace owner switches it on (developer page → Health) before a deferred test on a device.
- **App Store / TestFlight upload**, and any change to the secret key (`st_live_…`): always the human.

## Verify loop (run in this order, no phone needed until step 5)

1. `curl https://<handle>.strait.link/.well-known/apple-app-site-association`: `TeamID.bundleId` is listed.
2. `curl "https://strait.link/v1/tools/app-links?domain=<handle>.strait.link"` (no key) or the checker at
   https://straitlink.in/tools/ (MCP tool: `check_app_links`): no errors for iOS.
3. `curl "https://strait.link/v1/simulate?url=https://<handle>.strait.link/<slug>&ua=iphone&publishableKey=st_pub_live_…"`
   (dry run: no tap recorded, not billed; https://straitlink.in/docs/api/): `decision` and `location` are what you
   expect.
4. `swift build && swift test` in this repo, or the app's own tests: check the exit code is 0.
5. Then the human taps the link on a real iPhone (see below).

## Verify

Run these; don't assume.

```sh
# 1. The link domain serves the verification files with this app in them
curl https://<handle>.strait.link/.well-known/assetlinks.json              # Android: package + every SHA-256
curl https://<handle>.strait.link/.well-known/apple-app-site-association   # iPhone: TeamID.bundleId
#    (or the free checker: https://straitlink.in/tools/  ·  MCP tool: check_app_links)

# 2. Android verified the host (fresh install). Want: verified
adb shell pm get-app-links <package.name>   # Android only; on iPhone, long-press the link: "Open in <app>" means it verified
```

3. Tap a link from WhatsApp or Gmail on a real phone: the app opens on the right screen and `onLink` fires
   with `matched: true`. The tap and the open appear in Dashboard → Analytics.
4. Deferred (iPhone, once the owner has switched it on): delete the app, tap the link in Safari, then install your build and open it: `onLink`
   fires with `kind == .deferred` and `route == .fingerprint` (device matching on) or `.clipboard` (paste
   handoff on). The workspace picks these in your developer page → Health (device matching is off by
   default for new workspaces). iPhone install matching is live, off by default, and an Estimated match.

If links open the browser: a missing SHA-256 (most often the Play App Signing key from Play Console → App
integrity), a typo in the host, or the app was installed before the files were right (reinstall). See
https://straitlink.in/docs/troubleshooting/.

## Working on this repo

- Test: `swift build && swift test   # macOS with Xcode (XCTest)` (must pass before any commit; check the exit code).
- The match signature and the pure helpers are pinned by shared golden vectors
  (`Tests/**/*vectors*.json`): byte-identical copies live in every SDK (the signature vectors also in the engine). Never edit a vector file
  here alone; vectors change only through `shared-spec/` and land in every repo together.
- The package's public identity (name, scope, owner, domain) lives only in `brand.json`; change it with
  `shared-spec/scripts/rename-brand.sh` (all SDKs) or `node scripts/brand.mjs --write`.
- Wire names are part of the contract: query params `strait_click` / `strait_link`, storage keys `strait.*`,
  headers `X-Strait-*`. Don't rename them.
- Brand: the name is spelled Strait (never "Straight"; the tagline "Straight to the screen. On the record." is fine). Don't write superlatives ("best", "cheapest") or speed / match-rate numbers in
  docs or comments. iPhone links are live; iPhone install matching is live, off by default (the owner switches it on), and an Estimated match. Never call it beta, experimental or opt-in.

## More

- Docs for this SDK: https://straitlink.in/docs/sdks/ios/
- All docs: https://straitlink.in/docs/ · REST API: https://straitlink.in/docs/api/
- Strait from AI tools (MCP server: create links, check App Links files, trace taps): https://straitlink.in/ai/
