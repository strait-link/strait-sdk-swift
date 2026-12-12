# ADR 0001: opt-out switch `setEnabled(false)`

Date: 5 Nov 2026 · Status: accepted · Backlog: td2-27 · Same design as strait-sdk-react-native ADR 0002 (also -web, -android, -flutter)

## Problem
Apps in India (DPDP Act) and the EU (GDPR) often have to ask a person for consent before an attribution SDK
sends anything. Without a switch they must not start Strait at all, which also loses the deferred link, or
they pick a rival SDK that has one (Branch documents `disableTracking`; Adjust documents an enabled switch).

## Who it serves
App teams with a consent screen: one call when the person says no, one when they say yes.

## Options
1. **Do nothing**: apps skip `start()` until consent. Loses direct-link routing and the install's deferred link.
2. **A config flag at create time only**: can't change after a consent answer without recreating the client.
3. **A persisted runtime switch** `setEnabled(_:completion:)` + `isEnabled`, default on. **Chosen.**

## Design
- Stored as `strait.enabled` (`"0"` / `"1"`) in the configured `StraitStorage` (default `UserDefaults`); absent = on.
  `isEnabled` reads storage each time (UserDefaults is thread-safe), so no in-memory copy can drift.
- Off: every engine call is refused in the one HTTP helper (belt), and each entry point returns early (braces):
  no `/v1/open`, `/v1/event`, `/v1/match`, `/v1/handoff/claim`, `/v1/resolve`, `/v1/store-sheet`, `/v1/match-save`,
  debug fingerprint. Nothing is queued and no tap id is remembered. Turning it off deletes the saved queue and
  the remembered tap (data collected for sending is not sent after the person said no).
- Links: a link that carries its own destination (Universal Link to your own domain, custom scheme) still reaches the
  link callback, unreported. A Strait short link needs `/v1/resolve`, which records the tap, so it returns
  `matched: false, reason: "disabled"`; the app can open it in the browser if it wants.
- First launch while off: the once-per-install check is not marked done. `setEnabled(true)` in the same launch
  runs it then (the usual "consent screen on first launch" flow keeps its deferred link); otherwise the next
  start does.
- `doctor()` (a setup check that reads the public AASA / assetlinks file) is not a report and still works.

## Security lens
Spoofing / tampering: none new (local flag in the app's sandbox). Data exposure: the point of the change;
accepted risk = a storage read that fails reads as "on". Abuse / DoS: none (fewer requests).

## Architecture lens
No engine or wire change. Follow-up E3 (engine): a lookup-only `/v1/resolve` (`record:false`) would let short
links route while opted out.

## Update 5 Nov 2026: short links route while off (follow-up E3)
The engine now has `POST /v1/lookup` (engine ADR 0083): the same workspace-scoped lookup as `/v1/resolve`,
recording nothing (no tap, no open, no counter, no webhook, no tap id; Strait's code writes no IP or user
agent, while Cloudflare and Render keep their usual short-lived request logs, as for every request). While
off, a Strait short link is looked up there with the publishable key and the link's host + path only (no
query string, not even utm_source): no openId, platform, device class or app state. The link callback gets `matched: true`
with the destination and no `clickId`; nothing is queued, remembered or retried. A failed lookup (offline,
429, or an engine without it: 404, so it fails closed) comes back `reason: 'disabled'` as before. This is
the one engine call allowed while off; it bypasses the opt-out gate by name, nothing else does.

## Update 5 Nov 2026: follow-up F4 (`ops/run-1105/sdk-privacy-followups.md`)
`setEnabled(false)` on another thread while `/v1/resolve` was out made the call fail (at the gate, or the
network) and the link came back `reason: "network"`, with an open report handed to the queue (dropped by the
queue's own gate). A failed resolve now re-reads the switch and, when off, routes through `/v1/lookup` as an
opted-out tap does. A resolve reply that lands after the switch went off still routes (that request left while
on; the engine already has it), but its tap id is no longer remembered: `noteTap` checks the switch under the
tap lock, as Android does. The default `URLSession` User-Agent (`<App>/<build> CFNetwork/... Darwin/...`)
carries no device model, so the Android finding F1 does not apply here.

## Update 5 Nov 2026: follow-up F5, the legacy `Strait.resolveDeferredLink`
The older one-call API never read the switch: an opted-out app that still called it posted `/v1/match`, which
records an install. It now takes `storage:` with the same default as `StraitLinks` (`UserDefaultsStorage()`),
so an app on the defaults is covered with no code change; while `strait.enabled` is `"0"` it returns `.none`
with no call. Same fix as React Native (ADR 0002) and Flutter, where the default store is in memory and the
app passes `storage`.

## Update 5 Nov 2026: follow-up F7, the iPhone clipboard
Switched off while the first-launch check was out (after `/v1/match` answered with paste handoff on), the SDK
still read the clipboard, which shows iOS's paste prompt to a person who just said no; the claim itself was
already refused by the gate. The switch is now checked before the prompt-free detect and again between the
detect and the read (the read is what prompts). Found in the Unity port's review (`ops/run-1105/sdk-optout-2.md`).
The check then ends with the `/v1/match` answer (`no_match`) and is marked done: that request left while the SDK
was on and the engine already counted the install, so switching back on does not send a second match for the
same install (the paste step is not retried for it).

## Amendment 12 Dec 2026: waitForConsent
While waiting for consent the SDK behaves exactly as when it is off.
Ledger row GAP-9 (DPDP / GDPR): an app that must ask before anything is sent had to call `setEnabled(false)`
before `start()` on every first launch, and that stored a "no" the person never gave. Same design in every
Strait SDK (web, React Native, Capacitor, Android, Flutter, Swift, Unity).
- New option `waitForConsent: Bool = false` on `StraitLinksConfig` (and `StraitConfig`, for the legacy
  `Strait.resolveDeferredLink`). Options: do nothing (apps call `setEnabled(false)` first: wrong stored answer,
  easy to forget), a separate consent state (a second switch to keep in step with this one), or this option on
  top of the existing switch. **Chosen: the option**, no new storage key and no new wire.
- It changes only the case where `strait.enabled` is absent: the SDK is then off exactly as after
  `setEnabled(false)` (no engine call, nothing queued, no tap id, `isEnabled` false, the first-launch check left
  due). With the option, any stored value other than `"1"` also reads as off (the safe side; Swift's storage
  can't report a failed read, so an unexpected value is the unreadable case). Without it, the rule stays
  "anything but `"0"` is on".
- A stored answer always wins: `"1"` on, `"0"` off. `setEnabled(true)` stores `"1"` and runs the first-launch
  check that waited (existing behaviour); `setEnabled(false)` stores `"0"`.
- As when off, a Strait short link the person taps is looked up on `/v1/lookup`, which records nothing (host +
  path and the publishable key only). Every other engine call is refused.
- Security lens: less data leaves the device before consent; no new input, key or endpoint. Architecture: no
  engine change, one read of the same key (`StraitLinks.enabled(_:waitForConsent:)` shared by both entry points).
