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

    func testTooOldLinkIsNotDeliveredAndTheHookRunsOncePerLaunch() {
        let (h, box) = harness(min: "3.10", app: "3.9")
        h.strait.handle(urlString: "https://links.test/sale")
        h.strait.handle(urlString: "https://links.test/other")
        XCTAssertTrue(h.events.isEmpty, "a too-old app never gets the link")
        XCTAssertEqual(box.infos, [AppUpdateInfo(appVersion: "3.9", minVersion: "3.10", storeUrl: store, url: "https://links.test/sale")])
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
}
