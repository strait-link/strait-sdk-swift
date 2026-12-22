# Changelog

## 0.11.10 (22 Dec 2026)

- `strait.screenShown(_:)` (contract B29, shared-spec ADR 0013): call it on the screen your router opened for a
  link, within 30 s of the open. The SDK sends one note per link open (`POST /v1/open {kind: "screen", screen,
  openId}` of the last direct or matched deferred open, kept in memory only), saved and retried like an open
  report. Names: 1 to 64 of letters, digits and `_ . : / -`; anything else sends nothing. Nothing while switched
  off or waiting for consent (`waitForConsent`). Engines without it answer 400, which ends the note. The note never
  goes ahead of its open: it waits while the open is being sent, and queues behind it when the open is still queued
  offline (R1, shared-spec e14092e, b9ba8a2).
- "Please update the app" (J15, engine ADR 0240; contract B30, shared-spec ADR 0014): when the workspace set a
  minimum iPhone app version on the dashboard Apps page and this app is older, a matched link is not sent to
  `onLink`. `onUpdateRequired { info in }` runs instead, for every held-back link, or, when unset, a small sheet with
  "Update in the App Store" (needs the App Store ID), once per launch. The link is kept on the device for a day
  (`strait.pendingUpdateLink`, newest wins): the next `start()` after the update, within 24 hours, sends it to
  `onLink` once, reported as a direct link open. Nothing is saved while off or waiting for consent;
  `setEnabled(false)` deletes it. Off unless the workspace sets a minimum app version: the engine sends no
  `appUpdate` otherwise.
- Conformance vectors v19 (`screenNote`, `pendingUpdateLinkDue`, `SCREEN_WINDOW_MS`, `UPDATE_LINK_TTL_MS`).

## 0.11.9 (22 Dec 2026)

- Docs: iPhone install matching is live (proven on a real iPhone 13, iOS 26.1, 22 Dec 2026) and stays off by
  default until the workspace owner switches it on. The README and AGENTS.md no longer call it opt-in or say the
  real-iPhone run is pending. No code change.
- GAP-3: optional `asaToken` config (`{ try? AAAttribution.attributionToken() }`, iOS 14.3+). The SDK sends it as `asaToken` with the `/v1/match` that records the install, so Strait can ask Apple whether Apple Search Ads brought it (engine ADR 0264). Never on later launches; the SDK does not import AdServices.
- iPhone ad measurement (V13 GAP-4, docs/adr/0003-conversion-values.md, engine ADR 0272):
  `StraitLinks.updateConversionValue(_ fine:coarse:lockWindow:completion:)` calls AdAttributionKit (iOS 17.4+) and
  SKAdNetwork (16.1+ with coarse value and lock, 15.4 / 14.0 fine only) for the running iOS version. `StraitCoarseValue`,
  `StraitConversionError`. Sends nothing to Strait.
- Uninstall tracking (contract B33, shared-spec ADR 0017, engine ADR 0271; off until the workspace turns it on):
  `setPushToken(_ deviceToken: Data)` (or a hex `String`) sends the APNs token to `POST /v1/push-token` with the
  install tap, at most once a day or when it changes, never while opted out; `setEnabled(false)` asks the engine to
  forget it (`forget: true`). `StraitLinks.isUninstallCheck(userInfo)` / `uninstallCheckKey` mark the daily silent push.
- `handlePushOpen(url:launched:)` / `handlePushOpen(urlString:launched:)` (contract B32, shared-spec ADR 0016, engine
  ADR 0270): call it from `userNotificationCenter(_:didReceive:withCompletionHandler:)` with the push's link. It routes
  like any link and reports the open with route `push` (`/v1/resolve` for a short link, else `/v1/open`; queued and
  retried like every open), joined to the link's tap. `LinkRoute.push` is new: an exhaustive `switch` needs that case.
  Needs an engine with migration 0270 (an older engine records it as `app_link`).
- `waitForConsent` (contract B31, shared-spec ADR 0015): `StraitLinksConfig(…, waitForConsent: true)` starts the SDK
  switched off until the app calls `setEnabled(true)` after the person agreed (DPDP / GDPR consent first). Until then no
  open reports, events, install matching or clipboard reads; links still route (short links through `/v1/lookup`,
  which records nothing) and the first-launch install check waits for the answer. The answer is kept in `storage`.
  Also on the legacy `Strait.resolveDeferredLink(_:session:storage:waitForConsent:)`. Default `false`.
- "Came back" notes (contract B28, shared-spec ADR 0012): the SDK keeps the tap id of the link that brought the
  install (`strait.installTap`, written once by the install's first open) and sends at most three notes per install,
  ever: on day 1, 7 and 30 after the install, the first time the app starts or comes to the front that day
  (`POST /v1/open {kind: "return", day, clickId, openId: "r<day>-<tap id>"}`, saved and retried like an open report).
  No new identifier. Nothing while switched off; `setEnabled(false)` also deletes the install tap.
  Feeds the dashboard's Came back D1 / D7 / D30 columns. Conformance vectors v17 (`returnNote`). The privacy
  manifest's comment now names the notes; its data types are unchanged (Product interaction, not linked).
- `doctor()` fixes point where a developer can act, in the V13 dashboard's words (shared-spec ADR 0002 amendment,
  10 Dec 2026): app IDs and fingerprints → "step 2 of your developer page or Settings › Your app and website"; the
  publishable key and link domain → "step 1 of your developer page"; a secret key in the app → revoke it in "Developer ›
  Keys (sign in to Strait)". No retired screen names (Get started, Apps & stores, Secret keys). Same wording in every
  Strait SDK and the CLI; doctor vectors regenerated (byte-identical copies).
- README: Swift 6. A new Xcode 26 app (default actor isolation MainActor) builds the global `let strait` as written;
  a Swift 6 target without that setting needs `@MainActor let strait`. Checked with Xcode 26.6 for the iOS Simulator.

## 0.11.8 (10 Nov 2026)

- Privacy manifest (`PrivacyInfo.xcprivacy`) now declares **User ID** (`NSPrivacyCollectedDataTypeUserID`: linked to
  the user, not used for tracking, purposes App Functionality + Analytics), because `setUserId` (0.11.5) sends the
  app's own user id with later events. Ids that look like an email or phone are still hashed on the phone. Nothing
  else in the manifest or the SDK's behaviour changes. Update your App Store privacy answers if you call `setUserId`.

## 0.11.7 (10 Nov 2026)

- `setUserId` lower-cases an email the same way in every Strait SDK and the engine (contract B27 v16, shared-spec
  ADR 0011): letter by letter, with no language rules, `İ` → `i̇` (i + U+0307) and `Σ` → `σ` (never the word-final `ς`).
  No hash changes on iOS 16+ (the Swift 6 runtime already lowers this way); older iOS runtimes could give `ς` at
  the end of a word. ASCII emails keep their hash. Conformance vectors v16.

## 0.11.6 (10 Nov 2026)

- `setUserId` hashes more ways of writing a phone number, so none leaves the phone raw (contract B27 v15, shared-spec
  ADR 0010): `(+91) 98765 43210`, `00 91 …`, numbers copied from the contacts app (no-break spaces, invisible
  direction marks), Unicode dashes and the minus sign, `/`, `tel:` links, full-width digits and Indian / Arabic
  digits. An id with `＠` is hashed like one with `@`. **The hashed form of a phone now keeps its `+`:**
  `+91 98765 43210` and `0091 98765 43210` are sent as `sha256("+919876543210")` (E.164, as most apps store it);
  `98765 43210` stays `sha256("9876543210")`. Conformance vectors v15.

## 0.11.5 (10 Nov 2026)

- `setUserId(_:)` (contract B27, shared-spec ADR 0009): call it after your sign-in and `setUserId(nil)` on sign-out.
  Later `trackEvent` calls carry the id to your `app.event` webhook (`userId`, `userIdHashed`), so you can join Strait
  events to your own users and see which campaigns bring paying ones. Emails and phone numbers are hashed on the phone
  (SHA-256, CryptoKit) and never leave it raw. Memory only, never logged, cleared and not sent while switched off.
  Conformance vectors v14 (`userId` group; `installReferrer` is Android only).

## 0.11.4 (9 Nov 2026)

- The SDK now names itself when it reports an app open or install: `sdkVersion` is `ios/0.11.4`, not a bare `0.11.4`
  (contract B25, shared-spec ADR 0007). The same number can belong to the React Native SDK, so Strait couldn't tell which
  SDK an app runs; now the dashboard can say exactly when your app is on an older Swift SDK. `StraitLinks.sdkVersion` is
  still the plain number, and a wrapper's `StraitLinksConfig.sdkVersion` (Capacitor) still wins. Nothing else changes.

## 0.11.3 (9 Nov 2026)

- New: `StraitLinksConfig.sdkVersion`, for SDKs built on this one. The Capacitor plugin sets it to `capacitor/<version>`, so its
  open and install reports name the plugin instead of this SDK (contract B25, shared-spec ADR 0006); a saved report keeps it.
  nil or unusable = this SDK's own version, as before. Apps leave it nil; nothing changes for a native app.

## 0.11.2 (9 Nov 2026)

- iPhone install matching across IPv4 / IPv6 (contract B24, engine ADR 0101): when Safari tapped the link over IPv4
  and the app's first launch asks over IPv6, the engine's answer names its IPv4-only URL and the SDK asks once more
  there, with the same request (same openId, same fields, nothing new collected). A match there is `probable`
  (never `exact`). Nothing is sent while Strait is switched off, and the read-only `checkDeferred()` never asks twice.

## 0.11.1 (8 Nov 2026)

- `doctor()` (contract B23, shared-spec ADR 0002 amendment of 7 Nov): on a Strait link domain before Dashboard → Apps & stores is filled in (it answers 404 `{"error":"not configured"}`, the usual first-time state) the finding is now `app.none` with "Fill in Dashboard → Apps & stores (package name and SHA-256 fingerprint / Team ID and bundle ID), wait a minute, then check again", not `host.file_missing` ("use your Strait link domain as endpoint", which you already were). Every `app.none` fix now names those fields. 51 shared doctor vectors (was 43).
- README: starts with a guided setup section (no `strait init` for this platform yet: the iPhone quickstart, or the Strait MCP `get_started` prompt), before the manual quick start.
- README: the iPhone badge says "iPhone links: live · install matching: opt-in", the same words as the website and platform status (was "iPhone: live").

## 0.11.0 (7 Nov 2026)

- New: every request that records an app open or install (`/v1/open`, `/v1/resolve`, `/v1/match`,
  `/v1/handoff/claim`, saved reports sent later included) now also sends `appVersion`, your app's version
  (`CFBundleShortVersionString`), and `sdkVersion`, this SDK's version, so support can see which version a
  customer runs when links stop working. A report saved offline keeps the versions it was made with, so
  one sent after an app update still says the old version. Override with `StraitLinksConfig.appVersion`
  (or `StraitConfig.appVersion` for the legacy `Strait.resolveDeferredLink`). Trimmed and capped
  at 64 characters; left out when empty or not plain ASCII. Not sent with events, the opt-out
  `/v1/lookup`, or anything while switched off. No privacy manifest change: reading your app's version
  is not a required-reason API. New `StraitLinks.sdkVersion` and `currentAppVersion()`.
- Fix (privacy, F7): switching the SDK off during the first-launch check no longer reads the iPhone clipboard
  (paste handoff, which shows iOS's paste prompt). The switch is checked before the prompt-free "is there a link?"
  check and again before the read; nothing is claimed.
- Fix (privacy): the legacy `Strait.resolveDeferredLink` ignored the opt-out switch and still called
  `/v1/match` (one install row per call). It now reads the switch from `storage:` (default
  `UserDefaultsStorage()`, the same as `StraitLinks`); while off it sends nothing and returns `.none`. If
  you give `StraitLinks` another storage (e.g. an App Group), pass the same one here.
- Fix: switching the SDK off while a short link's `/v1/resolve` is still out no longer answers
  `reason: "network"`; the link routes through `/v1/lookup` as an opted-out tap does, and nothing is queued.
  A reply that lands after the switch went off keeps no tap.
- New: `setEnabled(_:completion:)`, an opt-out switch for consent flows (DPDP, GDPR). While off the SDK
  sends no open reports or events and does no deferred or clipboard matching (store sheet included);
  reports saved on the device and the remembered tap are deleted. Kept across launches (`strait.enabled`
  in `storage`); `setEnabled(true)` resumes and runs a first-launch check skipped while off. `isEnabled`
  reads it. Default on. Links that carry their own destination still reach `onLink`. A Strait short link
  still routes: while off the SDK asks the engine's `/v1/lookup` (key + host + path, no query), which records no
  tap, open or tap id, and queues no report; if that lookup fails (offline, or an engine without it) the
  link comes back `reason: "disabled"`. docs/adr/0001-opt-out.md; engine ADR 0083.
- New: a matched deferred `LinkEvent` has `match: MatchInfo?` (`method`, `confidence`), how the engine
  matched (`fingerprint`, `clipboard`, `test`, ...) and how sure it is (`exact`, `high`, `probable`); nil when
  not matched or the engine doesn't send it (engine ADR 0081). New `struct MatchInfo`.

## 0.10.0 (5 Nov 2026)

- Fix: reinstalls from a link are no longer lost. A phone restored from an iCloud or Finder backup
  put back the "deferred check done" flag (`UserDefaults`), so a reinstall skipped its deferred link
  and was never counted. New `StraitLinksConfig.installTime: () -> Double?` (epoch ms): the SDK
  stores it as `strait.installTime` and runs the check again when it changed; an app update, or an
  app updated from an older SDK, is never a new install (contract B6a, shared-spec ADR 0003). No app
  change needed: the default, `StraitLinksConfig.markerInstallTime()`, is the creation time of an
  empty marker file `Application Support/Strait/install-time` in a folder excluded from backup. The
  privacy manifest now declares the file timestamp API (C617.1).
- New: `trackEvent(_:..., eventId:)`, your order id; the engine stores each eventId once. Left out,
  the SDK makes one (`e_<base36 ms>_<12 chars>`), so a retry never counts twice. Events that can't be
  sent (offline, 429, 5xx) are kept in the open-report queue (`strait.pendingOpens`, without the key)
  and sent later to `/v1/event`; `pendingOpenReports` counts them (contract B13a, ADR 0004). The
  completion still means "accepted now". Existing calls compile unchanged.
- Fix: when the server is busy (429 or 5xx) the saved queue no longer sends its whole backlog on
  every foreground. A flush stops at the first 429/5xx and the queue waits 15–30 s, doubling each
  time in a row up to 1 hour, and at least the server's `Retry-After` (contract B14 backoff, C1,
  shared-spec ADR 0005). New opens and events are still sent once when they happen.
- Conformance vectors v11 (`firstLaunchState`, `retryDelay`, shared-spec 89bfc59).

## 0.9.5

- Faster start-up: `StraitLinks(config)` no longer compiles a regular expression. The first
  `NSRegularExpression` in a process loads ICU, which made `StraitLinks(config)` take 0.80 ms on the
  main thread; it now takes 0.02 ms (link-host checks are plain ASCII scans with the same rules,
  tested against the old regex code). One edge case now matches the other SDKs: a port written in
  non-ASCII digits (`a.com:١٢`) is no longer accepted as a link host. No API change.
- README: a "Size and speed" table (binary size in an app, start-up time, how each was measured).

## 0.9.4

- New `StraitLinks.doctor(bundleId:completion:)`: a setup check for debug builds (contract B23,
  shared-spec ADR 0002). One GET of `{endpoint}/.well-known/apple-app-site-association`, then the
  pure `doctorFindings(publishableKey:endpoint:platform:appId:file:)` over the key (publishable,
  secret or neither), the endpoint, the file and the bundle ID (`app.listed` when an appID ends
  with `.{bundleId}`; the title shows the full appID). Never throws, prints each finding, completes
  on `callbackQueue` with `DoctorReport { ok, findings }`. Same ids and wording in every SDK. No new
  dependency, no engine change.

## 0.9.3

- `/v1/resolve` and `/v1/open` reports (queued retries too) and the store sheet now send `deviceClass`
  (`"tablet"` on an iPad, `"phone"` on an iPhone; contract B14, engine ADR 0039). iPadOS Safari sends a
  Mac user agent, so only the app can tell Strait a tap came from an iPad. New
  `StraitLinksConfig.deviceClass` (defaults to the current device, `nil` sends nothing); older engines
  ignore the field. Conformance vectors v9 (the `deviceClass` size rule is exempt: iOS reads the model).
- Docs: iPhone links are live (tested on a real iPhone 16 Pro, iOS 26, 21 Oct 2026), iPhone install
  matching is opt-in (off until you choose it), the store sheet is new and the App Clip handoff is
  optional and not yet tried on a device, in the README, the reference app and the doc comments. No
  behaviour change.
- Reference app UI tests run on iPhone and iPad simulators (`SafariHomepageUITests` added).

## 0.9.2

- Fix: a link that opens the app while the first-launch deferred check is still running is no
  longer followed by that check's *match* either (0.9.1 held back only its "no link" event). The
  app stays on the screen the person just tapped instead of jumping to a stale pre-install
  destination. The engine still counts the install and records and attributes the match as before,
  the check is still marked done, and the match is not replayed to late `onLink` subscribers.
  `checkDeferred()` still completes with (and delivers) its answer (contract B6).
- Paste handoff: once a link has opened the app in this launch, the first-launch check no longer
  reads `UIPasteboard`, so iOS shows no "Allow Paste" prompt for an answer that won't be
  delivered. Checked again right after the prompt-free `detectPatterns`; a clipboard already read
  is claimed as before (contract B6/B19).
- Known gap (no API change): if the check had already sent its `onLinkStart` when the link arrived,
  no `onLink` event with that start's `id` follows. The documented pattern (loading on at any
  `onLinkStart`, off at any `onLink`) stays correct because the link's own start and event come
  after it; an app that tracks loading per `id` should also clear pending deferred ids when a
  `.direct` event arrives.

## 0.9.1

- Fix: a link that opens the app while the first-launch deferred check is still running is no
  longer followed by that check's "no link" event (`matched: false`, `no_match` or `network`).
  The documented SwiftUI setup (`start()` in `init`, links from `onOpenURL`) hit this on every
  first launch from a link: the link was delivered, then the check's `false`, so an app that
  routes home on `!matched` left the right screen (found with the React Native SDK on an Android
  emulator, 13 Oct). The check still runs and counts the install, and is marked done (or retried
  next launch) as before; only its no-link event is not delivered, and it sends no
  `onLinkStart` once a link is here (a loading state would never end). A deferred match is still
  delivered; `checkDeferred()` is unchanged (contract B6).

## 0.9.0

- Smaller public API (SDK-23, decision record: shared-spec `docs/adr/0001-sdk-public-api-surface.md`).
- The design tokens are internal: `StraitTokens`, `StraitColor`, `StraitColors` and the rest of
  `StraitTokens.swift` (about 230 symbols), plus `StraitTokens.dynamic(_:)` and `StraitColor.uiColor`.
  The SDK's own UI (`StraitPasteButton`) still uses them. A deep-link SDK shouldn't make its colour
  palette a versioned promise. The README's "Design tokens" section is gone. The reference app
  compiles its own copy of the two files.
- The contract helpers in `Core.swift` are internal: `classifyUrl`, `splitUrl`, `SplitUrl`,
  `normalizeLinkHosts`, `parseStraitLink`, `parseStraitClick`, `takeClickId`, `ClickIdSplit`,
  `ClassifiedUrl`, `pageLinkLongLink`, `pruneOpenQueue`, `rememberTap`, `eventClickId`, `staleTap`,
  `reportUrl`, `replyClickId`, `replyReferralCode`, `shouldRetryReport`, `newOpenId`,
  `replyPasteHandoff`, `replyInstallSettings`, `parseHandoffUrl`, `browserScreenWidth`,
  `AppStateTracker` and the queue and window constants; also `numStr` and `regionFromTimezone`. None
  were in the docs. Still public: `StraitLinks` and its types, `Strait.resolveDeferredLink`,
  `MatchResult`, `DeviceFields`, `InstallSettings`, `portraitScreenWidth`, `LinkRoute`,
  `AppStateAtLink`, `AppLifecycleState`, `computeSignature`, `h32`, the store sheet, the Paste button
  and the App Clip helpers.

## 0.8.2

- `checkDeferred()` (the debug / settings re-check) now sends `"record": false` on `/v1/match`, so the
  engine answers the match without adding an install, an open or an `install.matched` webhook
  (contract B6: it never adds an install). The once-per-install check is unchanged. Takes effect
  once the engine with `record` support is live; an older engine ignores the field.

## 0.8.1

- Real-device readiness (beta): `Examples/StraitReference`, a signable reference app
  (xcodegen) with Universal Links (`applinks:<host>`, UIKit scenes so a cold start is
  `closed`), the `straitref://` fallback, store sheet, Paste button, a Settings screen with
  the live runtime choice and an AASA check, an optional App Clip (`STRAIT_APP_CLIP=1`),
  `scripts/set-team.sh`, `build-device.sh`, `device-proof.sh` (XCUITest on a connected
  iPhone) and `testflight.sh` (archive + `-exportArchive` upload). Test plan in
  `Examples/StraitReference/TEST-PLAN.md`.
- `StraitLinks.lastInstallSettings` / `InstallSettings` / `replyInstallSettings(_:at:)`:
  the workspace's iPhone choice from the latest `/v1/match` reply, for settings and debug
  screens (never stored; nil before an answer or with an older engine).
- `StraitAppClip` (beta): App Clip -> full app handoff through a shared App Group
  (`saveInvocation` in the App Clip, `takeInvocation` once in the full app, 7-day window,
  https only), passed to `start(initialURL:)` for an exact deferred link.
- Design system v5: `StraitPasteButton` now defaults to the Strait look
  (`StraitPasteButton.straitConfiguration()`): the orange fill `#FF6A13` with ink text
  `#0F0D0A` (6.8:1) in light and dark, 8 pt corners, icon and label, at least 44 pt tall.
  Pass a `UIPasteControl.Configuration` to keep your own colours. New `StraitTokens`
  (generated from brand v5: colours light / dark, spacing, radii, type, durations) and
  `StraitTokens.dynamic(_:)` / `StraitColor.uiColor` for UIKit. Tests check the brand colour,
  AA contrast and that no blue or cool grey is in the palette.
- README: the common Strait SDK header (logo, promise, badges, links), a platform features
  table with the iPhone beta truth, Paste button screenshots, and "Docs and support".
- iPhone deferred-link method chosen by the customer at runtime (founder decision 10 Oct 2026):
  the once-per-install check reads the workspace's choice from the `/v1/match` reply
  (`ios.pasteHandoff`, Dashboard → Settings → iPhone installs) and reads the clipboard only
  when it is on and device matching found nothing (or is off). Nothing is baked into the app
  build and the choice is never stored, so changing it needs no app release. A reply without
  the field (older engine) means off. When `/v1/match` gets no answer, 429 or 5xx, the
  clipboard is left alone and the check runs again next launch. `StraitLinksConfig.clipboardBoost`
  is deprecated and ignored. New public function `replyPasteHandoff(_:)`.
- Clipboard boost order (B19): the first-launch deferred check now runs device matching
  (`/v1/match`) first; the clipboard is read and the handoff claimed only when that returns
  no match or fails. A device match no longer shows iOS's "Allow Paste" prompt. Both attempts
  share one `openId` and only the final `LinkEvent` is emitted. `StraitPasteButton` is unchanged.
- Store sheet (beta): `StraitLinks.openStoreSheet(url:options:presenter:completion:)` (also
  `Strait.openStoreSheet(_:…)`) shows `SKStoreProductViewController` or `SKOverlay` inside your
  app after `POST /v1/store-sheet`, saves the device match for that tap (`/v1/match-save`) and,
  opt-in, copies the clipboard-boost handoff link. New `StoreSheet`, `StoreProduct`,
  `StoreSheetOptions`, `StoreSheetResult`, `StoreSheetPresenting`, `SystemStoreSheetPresenter`
  (iOS), `StraitPasteboardWriting` (`SystemPasteboard` conforms).
- Old Firebase Dynamic Links (shared-spec/SDK-CONTRACT.md B22, conformance vectors v8). Add your
  `<x>.page.link` host to `linkHosts` (and keep `applinks:<x>.page.link` in your app build): a page.link
  **short** link is looked up through `/v1/resolve` like any short link (the engine matches the old host +
  code of links you imported), and a page.link **long** link (`https://<x>.page.link/?link=<url>&…`) opens
  its `link=` destination straight away, on the device, with no lookup. Only `*.page.link` hosts at the root
  path, only an http(s) `link`. New public function `pageLinkLongLink`. Not yet tested on a real iPhone.

- Referral codes (preview; shared-spec/proposals/referral-code.md, B21): a matched
  deferred `LinkEvent` (signal match, clipboard claim, `claimHandoff`) carries
  `referralCode` when the engine's reply has a valid one. Legacy `MatchResult` decodes
  `referralCode` too. New public function `replyReferralCode`.

## 0.8.0

- Optional iPhone clipboard boost (shared-spec/SDK-CONTRACT.md B19), **off by default**:
  `StraitLinksConfig(clipboardBoost: true)`. On the first launch only, the SDK asks iOS
  whether a web link is on the clipboard (`UIPasteboard.detectPatterns`, no prompt) and
  only then reads it (iOS shows its paste prompt). A Strait handoff link is claimed via
  `POST /v1/handoff/claim` for an exact match (`route: .clipboard`); anything else falls
  back to signal matching. With the default config the clipboard is never touched.
- `claimHandoff(text:)` / `claimHandoff(itemProviders:)`, `handoffAvailable(completion:)`
  and `StraitPasteButton` (Apple's `UIPasteControl`, iOS 16+, no prompt).
- New core function: `parseHandoffUrl(_:linkHosts:)` (conformance vectors v7); new
  route `clipboard`.
- Privacy manifest comment corrected: the server keeps a keyed hash (HMAC) of the IP
  address and of its IPv6 /64, plus the /24 or /48 network prefix, not "a truncated
  prefix".

## 0.7.2

- Privacy hardening (shared-spec/SDK-CONTRACT.md B18): the URL sent to `/v1/open` and
  `/v1/resolve`, and every report saved in the offline queue (`strait.pendingOpens`),
  is now host + path only; the query string and fragment are dropped, except the first
  `utm_source` pair, which the engine uses for channel attribution. Reports saved by an
  older version are stripped the next time the queue is read. Your app's `LinkEvent`
  (`rawUrl`, `url`, `params`) is unchanged.
- An expired remembered tap id (`strait.lastTap`, older than 7 days or unreadable) is now
  deleted at `start` and on `trackEvent`, instead of only being ignored.
- New core functions: `reportUrl(_:)`, `staleTap(_:now:)` (conformance vectors v6).

## 0.7.1

- Report the portrait screen width so a first launch in landscape still matches the tap
  (shared-spec/SDK-CONTRACT.md B17): `collectDevice()` now sends the shorter side of
  `UIScreen.main.bounds` (it sent the orientation-dependent width).
- New core function: `portraitScreenWidth(_:_:)` (conformance vectors v5).

## 0.7.0

- Every attributed open now supplies the tap id (shared-spec/SDK-CONTRACT.md B16):
  when `/v1/resolve` (Universal Link) or `/v1/match` (fingerprint) returns
  `clickId`, it is remembered as `strait.lastTap` and sent with conversion events.
  A reply without one (older engine) keeps the 0.6.0 behaviour (forget).
- New core function: `replyClickId` (conformance vectors v4).

## 0.6.0

- Conversion events carry the tap id (shared-spec/SDK-CONTRACT.md B15): the tap id
  of the last attributed link open (a browser hand-off `strait_click`) is remembered
  under `strait.lastTap` and sent as `clickId` with `trackEvent` for 7 days. A newer
  short-link or fingerprint open forgets it. `trackEvent(_, clickId:)` overrides it.
- New core API: `eventClickId`, `rememberTap`, `ATTRIBUTION_WINDOW_MS`
  (conformance vectors v3).

## 0.5.0

**Renamed to Strait** (breaking, clean break; no aliases for the old names).

- Package, product, module and targets: `StraitSDK`
  (`import StraitSDK`), test target `StraitSDKTests`. Repo / package identity
  `strait-sdk-swift`.
- Types (new names): `Strait`, `StraitConfig`, `StraitLinks`, `StraitLinksConfig`,
  `StraitStorage`, `StraitTransport`, `StraitHTTPResponse`, `StraitSubscription`;
  functions `parseStraitLink` / `parseStraitClick`.
- Wire params: `strait_link` and `strait_click` only.
- Storage keys: `strait.deferredChecked`, `strait.pendingOpens` (old values are ignored).
- brand.json is final (Strait, https://usestrait.com, strait.link; the copyright holder is now "The Strait authors").
- Shared vectors (`conformance-vectors.json`) follow the rename.

## 0.4.0

- Every link open is reported exactly once (shared-spec/SDK-CONTRACT.md B14).
  `LinkEvent.id` is now the open id (`newOpenId`, `o_<base36 ms>_<12 chars>`).
  Short links send `openId`, `appState`, `firstLaunch`, `at` with
  `/v1/resolve` (and fall back to `/v1/open` when the engine didn't record
  it); custom-scheme hand-offs and own https links are reported via
  `POST /v1/open` without delaying the event.
- Reports that get no answer, 429 or 5xx are saved in `StraitStorage` under
  `strait.pendingOpens` and retried on start, when the app becomes active and
  after any successful report (pruned to 7 days / 100). New
  `pendingOpenReports(completion:)` and `flushOpenReports(completion:)`.
- B4: a `strait_click` tap id is removed from the destination;
  `ClassifiedUrl.destination` gains `clickId` (source-breaking for code that
  pattern-matches it).
- B6/B8: the deferred `/v1/match` sends `openId` + `at`; the check is marked
  done only once the engine answered (no answer / 429 / 5xx → `network`,
  retried next launch). `checkDeferred()` sends no `openId`.
- New pure helpers checked against `conformance-vectors.json` v2:
  `parseStraitClick`, `takeClickId`, `pruneOpenQueue`, `shouldRetryReport`,
  `newOpenId`, `OPEN_QUEUE_MAX`, `OPEN_QUEUE_MAX_AGE_MS`.
- `at` is sent as whole milliseconds on `/v1/resolve`, `/v1/match` and `/v1/open`.
- `StraitStorage.getItem` can't fail (it returns `String?`), so the RN rule
  "unreadable storage = deferred already checked" has no Swift equivalent.

### Packaging

- Ready for Swift Package Manager: a version tag `vX.Y.Z` is the release
  (SwiftPM reads tags straight from the repo; no registry account). The release
  workflow builds and tests the tag on macOS and checks this changelog names it.
- The repo URL and copyright holder come from `brand.json` (README install block
  + LICENSE applied by `scripts/brand.mjs`). MIT `LICENSE` added.

## 0.3.0

- `StraitLinks` client at parity with the React Native SDK
  (shared-spec/SDK-CONTRACT.md B1–B6, B8–B13): Universal Links / custom scheme
  via `handle(url:)` / `handle(userActivity:)`, short-link resolve, app-state
  labels from UIApplication notifications, deferred check once per install,
  `onLink` with replay, `onLinkStart`, `checkDeferred`, `trackEvent`,
  `reportFingerprint`, `compareFingerprint`.
- Pure helpers ported 1:1 and checked against `conformance-vectors.json`:
  `browserScreenWidth`, `splitUrl`, `normalizeLinkHosts`, `parseStraitLink`,
  `classifyUrl`, `AppStateTracker`.
- `collectDevice().screenWidth` now uses `browserScreenWidth` (ceil), matching
  what Safari reports. `DeviceFields` and `collectDevice()` are public.
- `Strait.resolveDeferredLink` unchanged.

## 0.1.0

- Deferred match (`Strait.resolveDeferredLink`) with golden-vector signature parity.
