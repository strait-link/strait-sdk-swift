import XCTest
@testable import StraitSDK

/// J15 (lane LEDGER-SDK plan, engine ADR 0240): the workspace sets a minimum app version per OS on the Apps page;
/// the engine sends `appUpdate` on /v1/resolve, /v1/lookup and /v1/match. An app older than the minimum does not get
/// the link (it would land on the wrong page); the update prompt runs instead, at most once per launch.
final class AppUpdateTests: XCTestCase {
    // MARK: version compare

    func testCompareVersions() {
        XCTAssertEqual(compareVersions("3.9", "3.10"), -1)
        XCTAssertEqual(compareVersions("3.10", "3.9"), 1)
        XCTAssertEqual(compareVersions("4", "4.0.0"), 0)
        XCTAssertEqual(compareVersions("4.0.0", "4"), 0)
        XCTAssertEqual(compareVersions("3.10.1-beta", "3.10.1"), 0) // leading numeric part only
        XCTAssertEqual(compareVersions("3.10.1-beta", "3.10.2"), -1)
        XCTAssertEqual(compareVersions("10.0", "9.99"), 1)
        XCTAssertEqual(compareVersions(" 2.1 ", "2.1"), 0)
        XCTAssertNil(compareVersions("beta", "1.0"))
        XCTAssertNil(compareVersions("", "1.0"))
        XCTAssertNil(compareVersions("1.0", "v2"))
        XCTAssertNil(compareVersions("99999999999999999999", "1"), "a segment past Int is garbage, not a crash")
    }

    func testIsTooOld() {
        XCTAssertTrue(isTooOld(appVersion: "3.9", minVersion: "3.10"))
        XCTAssertFalse(isTooOld(appVersion: "3.10", minVersion: "3.10"))
        XCTAssertFalse(isTooOld(appVersion: "4", minVersion: "4.0.0"))
        XCTAssertFalse(isTooOld(appVersion: nil, minVersion: "3.10"), "unknown app version = never too old")
        XCTAssertFalse(isTooOld(appVersion: "garbage", minVersion: "3.10"))
        XCTAssertFalse(isTooOld(appVersion: "1.0", minVersion: "garbage"))
    }

    // MARK: parsing

    func testReplyAppUpdate() {
        let json: [String: Any] = ["appUpdate": [
            "ios": ["minVersion": "3.10", "storeUrl": "https://apps.apple.com/app/id1234567890"],
            "android": ["minVersion": "3.9"],
        ]]
        XCTAssertEqual(replyAppUpdate(json, os: "ios"), AppUpdateRule(minVersion: "3.10", storeUrl: "https://apps.apple.com/app/id1234567890"))
        XCTAssertEqual(replyAppUpdate(json, os: "android"), AppUpdateRule(minVersion: "3.9", storeUrl: nil))
        XCTAssertNil(replyAppUpdate(["matched": true], os: "ios"))
        XCTAssertNil(replyAppUpdate(["appUpdate": ["android": ["minVersion": "3.9"]]], os: "ios"))
        XCTAssertNil(replyAppUpdate(["appUpdate": ["ios": ["minVersion": 3]]], os: "ios"))
        XCTAssertNil(replyAppUpdate(["appUpdate": "x"], os: "ios"))
    }

    // MARK: the gate

    private let store = "https://apps.apple.com/app/id1234567890"
    private func routes(min: String?, store: String? = "https://apps.apple.com/app/id1234567890") -> [String: [String: Any]] {
        var reply: [String: Any] = ["matched": true, "longUrl": "https://shop.example/p/42", "linkId": "lnk_42", "recorded": true]
        if let min = min {
            var ios: [String: Any] = ["minVersion": min]
            if let store = store { ios["storeUrl"] = store }
            reply["appUpdate"] = ["ios": ios]
        }
        return ["/v1/match": ["matched": false], "/v1/open": ["ok": true], "/v1/resolve": reply, "/v1/lookup": reply]
    }

    private func harness(min: String?, app: String?, store: String? = "https://apps.apple.com/app/id1234567890") -> (Harness, Box) {
        let s = MemoryStorage()
        s.setItem(StraitLinks.deferredFlag, "1")
        let h = Harness(FakeEngine(routes(min: min, store: store)), storage: s, appVersion: app)
        let box = Box()
        h.strait.onUpdateRequired { box.infos.append($0) }
        h.start()
        return (h, box)
    }

    final class Box { var infos: [AppUpdateInfo] = [] }

    func testTooOldLinkIsNotDeliveredAndTheHookRunsForEveryWithheldLink() {
        let (h, box) = harness(min: "3.10", app: "3.9")
        h.strait.handle(urlString: "https://links.test/sale")
        h.strait.handle(urlString: "https://links.test/other")
        XCTAssertTrue(h.events.isEmpty, "a too-old app never gets the link")
        XCTAssertEqual(box.infos, [
            AppUpdateInfo(appVersion: "3.9", minVersion: "3.10", storeUrl: store, url: "https://links.test/sale"),
            AppUpdateInfo(appVersion: "3.9", minVersion: "3.10", storeUrl: store, url: "https://links.test/other"),
        ], "L43-2: the hook runs for every withheld link")
        var late: [LinkEvent] = []
        h.strait.onLink { late.append($0) }
        XCTAssertTrue(late.isEmpty, "nor is it replayed to a later subscriber")
    }

    func testNewEnoughAppGetsTheLink() {
        let (h, box) = harness(min: "3.10", app: "3.10.0")
        h.strait.handle(urlString: "https://links.test/sale")
        XCTAssertEqual(h.events.map(\.url), ["https://shop.example/p/42"])
        XCTAssertTrue(box.infos.isEmpty)
    }

    func testNoMinimumOrUnknownVersionDeliversAsBefore() {
        let (a, boxA) = harness(min: nil, app: "1.0")
        a.strait.handle(urlString: "https://links.test/sale")
        XCTAssertEqual(a.events.count, 1)
        let (b, boxB) = harness(min: "3.10", app: nil)
        b.strait.handle(urlString: "https://links.test/sale")
        XCTAssertEqual(b.events.count, 1)
        XCTAssertTrue(boxA.infos.isEmpty && boxB.infos.isEmpty)
    }

    func testOptedOutLookupIsGatedToo() {
        let (h, box) = harness(min: "4", app: "3.9")
        h.strait.setEnabled(false)
        h.strait.handle(urlString: "https://links.test/sale")
        XCTAssertEqual(h.engine.calls(to: "/v1/lookup").count, 1)
        XCTAssertTrue(h.events.isEmpty)
        XCTAssertEqual(box.infos.map(\.minVersion), ["4"])
        XCTAssertEqual(h.storage.getItem(Self.keptKey) ?? "", "", "off: the link is not kept (F43-1)")
    }

    func testDeferredMatchIsGated() {
        var r = routes(min: "3.10")
        r["/v1/match"] = r["/v1/resolve"]
        let h = Harness(FakeEngine(r), appVersion: "3.9")
        let box = Box()
        h.strait.onUpdateRequired { box.infos.append($0) }
        h.start()
        XCTAssertTrue(h.events.isEmpty)
        XCTAssertEqual(box.infos, [AppUpdateInfo(appVersion: "3.9", minVersion: "3.10", storeUrl: store, url: "https://shop.example/p/42")])
    }

    func testNoHookAndNoStoreUrlStillWithholdsTheLink() {
        let s = MemoryStorage()
        s.setItem(StraitLinks.deferredFlag, "1")
        let h = Harness(FakeEngine(routes(min: "3.10", store: nil)), storage: s, appVersion: "3.9")
        h.start()
        h.strait.handle(urlString: "https://links.test/sale")
        XCTAssertTrue(h.events.isEmpty, "no sheet (iOS needs the store URL) but the link still is not handed over")
    }

    // MARK: F43-1, "Strait keeps the link for a day" (book frame J15, contract B30)

    static let keptKey = "strait.pendingUpdateLink"
    private static let t0: Double = 1_800_000_000_000
    private func kept(_ url: String, _ at: Double, _ min: String) -> String {
        String(data: try! JSONSerialization.data(withJSONObject: ["url": url, "at": Int64(at), "minVersion": min], options: .sortedKeys), encoding: .utf8)!
    }
    private func keptValue(_ s: MemoryStorage) -> [String: Any]? {
        s.getItem(Self.keptKey).flatMap { $0.data(using: .utf8) }.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }
    private func launch(_ s: MemoryStorage, app: String?, at: Double, routes r: [String: [String: Any]]? = nil, consent: Bool = false) -> (Harness, Box) {
        let h = Harness(FakeEngine(r ?? routes(min: "3.10")), storage: s, appVersion: app, waitForConsent: consent)
        h.clock.t = at
        let box = Box()
        h.strait.onUpdateRequired { box.infos.append($0) }
        h.start()
        return (h, box)
    }
    private func storage() -> MemoryStorage {
        let s = MemoryStorage()
        s.setItem(StraitLinks.deferredFlag, "1")
        return s
    }

    func testPendingUpdateLinkDuePure() {
        let s = kept("https://shop.example/p/1", Self.t0, "3.10")
        XCTAssertEqual(UPDATE_LINK_TTL_MS, 86_400_000)
        XCTAssertEqual(pendingUpdateLinkDue(s, appVersion: "3.10", now: Self.t0), "https://shop.example/p/1")
        XCTAssertEqual(pendingUpdateLinkDue(s, appVersion: "3.10.0", now: Self.t0 + UPDATE_LINK_TTL_MS - 1), "https://shop.example/p/1")
        XCTAssertNil(pendingUpdateLinkDue(s, appVersion: "3.9.9", now: Self.t0 + 1))
        XCTAssertNil(pendingUpdateLinkDue(s, appVersion: nil, now: Self.t0 + 1))
        XCTAssertNil(pendingUpdateLinkDue(s, appVersion: "3.10", now: Self.t0 + UPDATE_LINK_TTL_MS))
        XCTAssertNil(pendingUpdateLinkDue(s, appVersion: "3.10", now: Self.t0 - 1))
        for bad in [nil, "", "{", "null", "[]", "{\"url\":\"u\",\"at\":true,\"minVersion\":\"3\"}", "{\"url\":\"u\",\"at\":\"1800000000000\",\"minVersion\":\"3\"}"] {
            XCTAssertNil(pendingUpdateLinkDue(bad, appVersion: "9", now: Self.t0 + 1), bad ?? "nil")
        }
    }

    func testWithheldLinkIsKeptAndTheNewestTapWins() {
        let s = storage()
        var r = routes(min: "3.10")
        let (h, _) = launch(s, app: "3.9", at: Self.t0, routes: r)
        h.strait.handle(urlString: "https://links.test/sale")
        XCTAssertEqual(keptValue(s)?["url"] as? String, "https://shop.example/p/42")
        XCTAssertEqual(keptValue(s)?["at"] as? Double, Self.t0)
        XCTAssertEqual(keptValue(s)?["minVersion"] as? String, "3.10")
        r["/v1/resolve"]?["longUrl"] = "https://shop.example/p/9"
        h.engine.routes = r
        h.clock.t = Self.t0 + 5
        h.strait.handle(urlString: "https://links.test/other")
        XCTAssertEqual(keptValue(s)?["url"] as? String, "https://shop.example/p/9")
        XCTAssertEqual(keptValue(s)?["at"] as? Double, Self.t0 + 5)
    }

    func testNoHookTheSheetCaseKeepsItToo() {
        let s = storage()
        let h = Harness(FakeEngine(routes(min: "3.10", store: nil)), storage: s, appVersion: "3.9")
        h.start()
        h.strait.handle(urlString: "https://links.test/sale")
        XCTAssertEqual(keptValue(s)?["url"] as? String, "https://shop.example/p/42")
    }

    func testAfterTheUpdateTheNextStartDeliversItOnceAsADirectOpen() throws {
        let s = storage()
        let (first, _) = launch(s, app: "3.9", at: Self.t0)
        first.strait.handle(urlString: "https://links.test/sale")
        let (next, box) = launch(s, app: "3.10", at: Self.t0 + 60_000)
        XCTAssertEqual(next.events.map(\.url), ["https://shop.example/p/42"])
        let e = try XCTUnwrap(next.events.first)
        XCTAssertEqual(e.kind, .direct)
        XCTAssertTrue(e.matched)
        XCTAssertEqual(e.appState, .closed)
        XCTAssertTrue(box.infos.isEmpty)
        XCTAssertEqual(s.getItem(Self.keptKey), "")
        let opens = next.engine.calls(to: "/v1/open").compactMap(\.body)
        XCTAssertEqual(opens.map { $0["kind"] as? String }, ["direct"])
        XCTAssertTrue(next.engine.calls(to: "/v1/resolve").isEmpty, "the destination itself, not the short link again")
        let (again, _) = launch(s, app: "3.10", at: Self.t0 + 120_000)
        XCTAssertTrue(again.events.isEmpty, "once ever")
    }

    func testStillTooOldOnTheNextStartKeepsIt() {
        let s = storage()
        let value = kept("https://shop.example/p/1", Self.t0, "3.10")
        s.setItem(Self.keptKey, value)
        let (next, _) = launch(s, app: "3.9.5", at: Self.t0 + 1000)
        XCTAssertTrue(next.events.isEmpty)
        XCTAssertEqual(s.getItem(Self.keptKey), value)
    }

    func testExpiredOrInvalidIsClearedAndNothingDelivered() {
        for value in [kept("https://shop.example/p/1", Self.t0 - UPDATE_LINK_TTL_MS, "3.10"), "{oops", kept("", Self.t0, "3.10")] {
            let s = storage()
            s.setItem(Self.keptKey, value)
            let (next, _) = launch(s, app: "4", at: Self.t0)
            XCTAssertTrue(next.events.isEmpty, value)
            XCTAssertEqual(s.getItem(Self.keptKey), "", value)
        }
    }

    func testL43_2SecondGatedLinkCallsTheHookAgainAndANonGatedLinkIsDelivered() {
        let s = storage()
        var r = routes(min: "3.10")
        let (h, box) = launch(s, app: "3.9", at: Self.t0, routes: r)
        h.strait.handle(urlString: "https://links.test/sale")
        r["/v1/resolve"]?["longUrl"] = "https://shop.example/p/2"
        h.engine.routes = r
        h.strait.handle(urlString: "https://links.test/two")
        XCTAssertEqual(box.infos.count, 2)
        XCTAssertEqual(keptValue(s)?["url"] as? String, "https://shop.example/p/2")
        h.engine.routes["/v1/resolve"] = ["matched": true, "longUrl": "https://shop.example/p/3", "recorded": true]
        h.strait.handle(urlString: "https://links.test/three")
        XCTAssertEqual(h.events.map(\.url), ["https://shop.example/p/3"])
        XCTAssertEqual(box.infos.count, 2)
    }

    func testOffClearsItAndConsentPendingKeepsAndDeliversNothing() {
        let s = storage()
        let (a, _) = launch(s, app: "3.9", at: Self.t0)
        a.strait.handle(urlString: "https://links.test/sale")
        XCTAssertFalse((s.getItem(Self.keptKey) ?? "").isEmpty)
        a.strait.setEnabled(false)
        XCTAssertEqual(s.getItem(Self.keptKey), "")

        let s2 = storage()
        let value = kept("https://shop.example/p/1", Self.t0, "3.10")
        s2.setItem(Self.keptKey, value)
        let (b, _) = launch(s2, app: "3.10", at: Self.t0 + 1, consent: true)
        XCTAssertTrue(b.events.isEmpty)
        XCTAssertEqual(s2.getItem(Self.keptKey), value)

        let s3 = storage()
        let (c, box) = launch(s3, app: "3.9", at: Self.t0, consent: true)
        c.strait.handle(urlString: "https://links.test/sale")
        XCTAssertEqual(box.infos.count, 1)
        XCTAssertNil(s3.getItem(Self.keptKey))
    }
}
