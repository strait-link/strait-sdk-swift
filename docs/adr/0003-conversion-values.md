# ADR 0003: SKAdNetwork / AdAttributionKit conversion values

Date: 14 Dec 2026 · Status: accepted · Ledger: V13 GAP-4 (founder decision 14 Dec) · Engine side: engine ADR 0272
(postback copies, migration 0272)

## Problem
iPhone paid ads (Meta, Google, TikTok, Apple Search Ads) are measured by Apple's privacy frameworks, SKAdNetwork
(iOS 14+) and AdAttributionKit (iOS 17.4+). The app must set a conversion value as the person does things; Apple
puts it in the signed postback. Apple has four update APIs across iOS versions, two frameworks, and asks apps
measured by both to call both. Branch, AppsFlyer and Adjust wrap this; Strait did not.

## Who it serves
The developer (one call instead of four `#available` branches) and the marketing team (the values they pick reach the
ad networks and, as winning copies, Strait: engine ADR 0272).

## Options
1. **Do nothing**: each app writes its own `#available` ladder.
2. **A conversion-value schema** (events mapped to values in the dashboard, pushed to the SDK). Larger; later.
3. **Chosen: one call.** `StraitLinks.updateConversionValue(_ fine: Int, coarse: StraitCoarseValue, lockWindow:
   Bool = false, completion:)` (static: it needs no config and sends nothing to Strait).

## Design (Apple docs, read 14 Dec 2026)
- iOS 17.4+: AdAttributionKit `Postback.updateConversionValue(_:coarseConversionValue:lockPostback:)` **and**
  SKAdNetwork `updatePostbackConversionValue(_:coarseValue:lockWindow:completionHandler:)` ("If your framework is
  integrated with both AdAttributionKit and SKAdNetwork, call APIs from both").
- iOS 16.1 to 17.3: SKAdNetwork with coarse value and lock. 15.4 to 16.0: `updatePostbackConversionValue(_:
  completionHandler:)` (fine only). 14.0 to 15.3: `updateConversionValue(_:)` (fine only). Earlier, macOS, other
  platforms: `StraitConversionError.unavailable`, nothing called.
- `fine` must be 0 to 63 (`outOfRange` otherwise, nothing called). `completion` gets the first error, or nil.
- The version ladder is a pure function (`conversionCalls`), tested on every boundary; the Apple calls sit behind a
  small backend protocol, so tests run on macOS. Compiled for iOS with `xcodebuild -destination generic/platform=iOS`.
- Not tied to the opt-out switch: nothing leaves for Strait; Apple's frameworks are the privacy layer. Documented.

## Not in scope
A schema / remote config of values; reading postbacks in the app (Apple never shows them to the app).
