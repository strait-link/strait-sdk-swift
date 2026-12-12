import XCTest
@testable import StraitSDK

/// GAP-9 (docs/adr/0001-opt-out.md, amendment 12 Dec 2026): `waitForConsent: true` = off until the app stores an
/// answer with `setEnabled`. A stored answer always wins; without the option nothing changes.
final class ConsentTests: XCTestCase {
    private let engineRoutes: [String: [String: Any]] = [
        "/v1/match": ["matched": false], "/v1/event": ["ok": true], "/v1/open": ["ok": true],
    ]

    private func track(_ h: Harness, _ name: String) -> Bool? {
        var ok: Bool?
        h.strait.trackEvent(name, eventId: "ord_1") { ok = $0 }
        return ok
    }

    /// Start, a direct link, an event and a flush: the calls an app makes on a first launch.
    private func use(_ h: Harness) -> Bool? {
        h.start()
        h.strait.handle(urlString: "acme://product/42")
        let ok = track(h, "purchase")
        h.strait.flushOpenReports()
        return ok
    }

    func testPendingSendsNothingKeepsNothingAndReadsOff() {
        let s = MemoryStorage()
        let h = Harness(FakeEngine(engineRoutes), storage: s, waitForConsent: true)
        XCTAssertFalse(h.strait.isEnabled)
        h.strait.setUserId("u_1")
        XCTAssertEqual(use(h), false)
        XCTAssertEqual(h.engine.calls.map(\.path), [])
        XCTAssertTrue(h.events.contains { $0.matched && $0.rawUrl == "acme://product/42" }, "own links still route")
        var pending = -1
        h.strait.pendingOpenReports { pending = $0 }
        XCTAssertEqual(pending, 0, "nothing queued")
        XCTAssertEqual(s.getItem("strait.lastTap") ?? "", "", "no tap id kept")
        XCTAssertEqual(s.getItem("strait.deferredChecked") ?? "", "", "the first-launch check is still due")
        XCTAssertNil(s.getItem(StraitLinks.enabledKey), "no answer is stored for the person")
    }

    func testAgreeRunsTheFirstLaunchCheckAndSends() {
        let s = MemoryStorage()
        let h = Harness(FakeEngine(engineRoutes), storage: s, waitForConsent: true)
        h.start()
        XCTAssertEqual(h.engine.calls.map(\.path), [])
        var done = false
        h.strait.setEnabled(true) { done = true }
        XCTAssertTrue(done)
        XCTAssertEqual(s.getItem(StraitLinks.enabledKey), "1")
        XCTAssertTrue(h.strait.isEnabled)
        XCTAssertEqual(h.engine.calls.map(\.path), ["/v1/match"])
        XCTAssertEqual(s.getItem("strait.deferredChecked"), "1")
        XCTAssertEqual(track(h, "purchase"), true)
        XCTAssertEqual(h.engine.calls.map(\.path), ["/v1/match", "/v1/event"])
    }

    func testRefuseStoresOffAndSendsNothing() {
        let s = MemoryStorage()
        let h = Harness(FakeEngine(engineRoutes), storage: s, waitForConsent: true)
        h.strait.setEnabled(false)
        XCTAssertEqual(s.getItem(StraitLinks.enabledKey), "0")
        XCTAssertEqual(use(h), false)
        XCTAssertEqual(h.engine.calls.map(\.path), [])
    }

    func testStoredAnswerWinsOverTheOption() {
        let on = MemoryStorage()
        on.setItem(StraitLinks.enabledKey, "1")
        let h = Harness(FakeEngine(engineRoutes), storage: on, waitForConsent: true)
        XCTAssertTrue(h.strait.isEnabled)
        XCTAssertEqual(use(h), true)
        XCTAssertTrue(h.engine.calls.map(\.path).contains("/v1/match"))

        let off = MemoryStorage()
        off.setItem(StraitLinks.enabledKey, "0")
        for wait in [true, false] {
            let h = Harness(FakeEngine(engineRoutes), storage: off, waitForConsent: wait)
            XCTAssertFalse(h.strait.isEnabled)
            XCTAssertEqual(use(h), false)
            XCTAssertEqual(h.engine.calls.map(\.path), [])
        }
    }

    func testUnreadableAnswerWithTheOptionIsOff() {
        let s = MemoryStorage()
        s.setItem(StraitLinks.enabledKey, "garbled")
        let h = Harness(FakeEngine(engineRoutes), storage: s, waitForConsent: true)
        XCTAssertFalse(h.strait.isEnabled)
        XCTAssertEqual(use(h), false)
        XCTAssertEqual(h.engine.calls.map(\.path), [])
    }

    func testWithoutTheOptionNothingChanges() {
        // Absent answer: on, the first-launch check runs at start (today's behaviour).
        let h = Harness(FakeEngine(engineRoutes))
        XCTAssertTrue(h.strait.isEnabled)
        XCTAssertEqual(use(h), true)
        XCTAssertEqual(h.engine.calls.first?.path, "/v1/match")
        XCTAssertTrue(h.engine.calls.map(\.path).contains("/v1/event"))
        // An unreadable answer still reads as on without the option.
        let s = MemoryStorage()
        s.setItem(StraitLinks.enabledKey, "garbled")
        XCTAssertTrue(Harness(FakeEngine(engineRoutes), storage: s).strait.isEnabled)
        XCTAssertFalse(StraitLinksConfig(publishableKey: "st_pub_test_x", endpoint: "https://links.test").waitForConsent, "default false")
    }
}
