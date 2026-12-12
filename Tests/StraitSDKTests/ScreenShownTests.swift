import XCTest
@testable import StraitSDK

/// B29 (shared-spec ADR 0013): the app confirms the screen it opened for the last link open, once, within 30 s.
/// Port of sdk-react-native/test/screen-shown.test.ts.
private let CLICK = "3f2a9c1e-7b4d-4e8a-9c0f-1a2b3c4d5e6f"
private let DIRECT = "straitlink://shop.example/p/1"
private let ok: [String: [String: Any]] = [
    "/v1/match": ["matched": false],
    "/v1/resolve": ["matched": true, "recorded": true, "longUrl": "https://shop.example/p/1", "clickId": CLICK],
    "/v1/open": ["ok": true],
]

private func returning() -> MemoryStorage {
    let s = MemoryStorage()
    s.setItem("strait.deferredChecked", "1") // not the first launch
    return s
}

private func screens(_ h: Harness) -> [[String: Any]] {
    h.engine.calls(to: "/v1/open").compactMap(\.body).filter { $0["kind"] as? String == "screen" }
}

private func queue(_ h: Harness) -> [[String: Any]] {
    let raw = h.storage.getItem(StraitLinks.queueKey) ?? "[]"
    return (try? JSONSerialization.jsonObject(with: Data(raw.utf8)) as? [[String: Any]]) ?? []
}

final class ScreenNoteTests: XCTestCase {
    private let last = LinkOpenMark(openId: "o-1", at: 1_800_000_000_000)
    private let T: Double = 1_800_000_000_000

    func testValidNameInsideTheWindowGivesTheNote() {
        XCTAssertEqual(SCREEN_WINDOW_MS, 30_000)
        XCTAssertEqual(screenNote("ProductScreen", last: last, now: T + 1200), ScreenNote(openId: "o-1", screen: "ProductScreen"))
        XCTAssertEqual(screenNote("shop/p:slug_v2.detail-x", last: last, now: T), ScreenNote(openId: "o-1", screen: "shop/p:slug_v2.detail-x"))
        let long = String(repeating: "S", count: 64)
        XCTAssertEqual(screenNote(long, last: last, now: T + SCREEN_WINDOW_MS), ScreenNote(openId: "o-1", screen: long))
    }

    func testAnythingElseIsNil() {
        XCTAssertNil(screenNote("ProductScreen", last: last, now: T + SCREEN_WINDOW_MS + 1))
        XCTAssertNil(screenNote("ProductScreen", last: last, now: T - 1))
        for bad in ["", String(repeating: "S", count: 65), "Product Screen", " ProductScreen", "a@b.co", "दुकान", "Shop👟", "A\n"] {
            XCTAssertNil(screenNote(bad, last: last, now: T + 1), bad)
        }
        XCTAssertNil(screenNote("ProductScreen", last: nil, now: T + 1))
        XCTAssertNil(screenNote("ProductScreen", last: LinkOpenMark(openId: "", at: T), now: T + 1))
        XCTAssertNil(screenNote("ProductScreen", last: LinkOpenMark(openId: "o-1", at: .nan), now: T + 1))
        XCTAssertNil(screenNote("ProductScreen", last: LinkOpenMark(openId: "o-1", at: .infinity), now: T + 1))
    }
}

final class ScreenShownTests: XCTestCase {
    func testSendsOneNoteForTheLastLinkOpenWithTheScreenAndTheOpenId() throws {
        let h = Harness(FakeEngine(ok), storage: returning(), appVersion: "2.1.0")
        h.start(DIRECT)
        h.clock.advance(1500)
        h.strait.screenShown("ProductScreen")
        let notes = screens(h)
        XCTAssertEqual(notes.count, 1)
        let body = try XCTUnwrap(notes.first)
        XCTAssertEqual(Set(body.keys), ["publishableKey", "openId", "kind", "screen", "platform", "at", "appVersion", "sdkVersion"])
        XCTAssertEqual(body["openId"] as? String, h.events.first?.id)
        XCTAssertEqual(body["screen"] as? String, "ProductScreen")
        XCTAssertEqual(body["platform"] as? String, "ios")
        XCTAssertEqual(body["at"] as? Double, 1_001_500)
        XCTAssertEqual(body["appVersion"] as? String, "2.1.0")
        XCTAssertEqual(body["sdkVersion"] as? String, "ios/\(StraitLinks.sdkVersion)")
        XCTAssertNotNil(body["publishableKey"] as? String)
        h.strait.screenShown("ProductScreen") // a second call for the same open: nothing
        h.strait.screenShown("Other")
        XCTAssertEqual(screens(h).count, 1)
    }

    func testAShortLinkCountsAndABadNameKeepsTheOpenForAGoodOne() {
        let h = Harness(FakeEngine(ok), storage: returning())
        h.start("https://links.test/sale")
        h.strait.screenShown("Product Screen")
        XCTAssertEqual(screens(h).count, 0)
        h.strait.screenShown("Sale")
        XCTAssertEqual(screens(h).map { [$0["openId"] as? String, $0["screen"] as? String] }, [[h.events.first?.id, "Sale"]])
    }

    func testAMatchedDeferredOpenCountsAnUnmatchedCheckDoesNot() {
        var routes = ok
        routes["/v1/match"] = ["matched": true, "clickId": CLICK, "longUrl": "https://shop.example/p/1"]
        let h = Harness(FakeEngine(routes))
        h.start()
        h.strait.screenShown("ProductScreen")
        XCTAssertEqual(h.events.first?.kind, .deferred)
        XCTAssertEqual(screens(h).map { $0["openId"] as? String }, [h.events.first?.id])

        let none = Harness(FakeEngine(ok))
        none.start()
        none.strait.screenShown("Home")
        XCTAssertEqual(screens(none).count, 0)
    }

    func testNothingAfterTheWindowNothingWithNoLinkOpen() {
        let h = Harness(FakeEngine(ok), storage: returning())
        h.start()
        h.strait.screenShown("Home")
        let late = Harness(FakeEngine(ok), storage: returning())
        late.start(DIRECT)
        late.clock.advance(SCREEN_WINDOW_MS + 1)
        late.strait.screenShown("ProductScreen")
        XCTAssertEqual(screens(h).count + screens(late).count, 0)
    }

    func testANewLinkOpenReplacesTheOldOne() {
        let h = Harness(FakeEngine(ok), storage: returning())
        h.start(DIRECT)
        h.clock.advance(5000)
        h.strait.handle(urlString: "straitlink://shop.example/p/2")
        h.strait.screenShown("ProductScreen")
        XCTAssertEqual(h.events.count, 2)
        XCTAssertEqual(screens(h).map { $0["openId"] as? String }, [h.events[1].id])
    }

    func testNoAnswerQueuesItsOwnEntryThenFlushes400EndsIt() throws {
        let h = Harness(FakeEngine(ok), storage: returning(), appVersion: "2.1.0")
        h.engine.modes["/v1/open"] = .offline
        h.start(DIRECT)
        h.strait.screenShown("ProductScreen")
        let id = try XCTUnwrap(h.events.first?.id)
        let q = queue(h)
        XCTAssertEqual(q.map { [$0["openId"] as? String, $0["kind"] as? String] }, [[id, "direct"], [id, "screen"]])
        let entry = q[1]
        XCTAssertEqual(Set(entry.keys), ["type", "openId", "kind", "screen", "platform", "at", "appVersion", "sdkVersion"])
        XCTAssertEqual(entry["type"] as? String, "screen")
        XCTAssertEqual(entry["screen"] as? String, "ProductScreen")
        XCTAssertEqual(entry["at"] as? Double, 1_000_000)
        h.engine.modes["/v1/open"] = nil
        h.strait.flushOpenReports()
        XCTAssertEqual(queue(h).count, 0)
        let sent = try XCTUnwrap(screens(h).last)
        XCTAssertEqual(Set(sent.keys), ["publishableKey", "openId", "kind", "screen", "platform", "at", "appVersion", "sdkVersion"])
        XCTAssertEqual(sent["openId"] as? String, id)
        XCTAssertEqual(sent["at"] as? Double, 1_000_000)

        // An engine without ADR 0129 answers 400: done, nothing queued.
        let old = Harness(FakeEngine(ok), storage: returning())
        old.engine.modes["/v1/open"] = .status(400)
        old.start(DIRECT)
        old.strait.screenShown("ProductScreen")
        XCTAssertEqual(screens(old).count, 1)
        XCTAssertEqual(queue(old).filter { $0["kind"] as? String == "screen" }.count, 0)
    }

    // R1 (ADR 0013 "Never ahead of its open"): the engine drops a note whose open it has not stored.
    func testOpenQueuedOfflineTheNoteIsNotSentItWaitsBehindTheOpen() throws {
        let h = Harness(FakeEngine(ok), storage: returning())
        h.engine.modes["/v1/open"] = .offline
        h.start(DIRECT)
        h.strait.screenShown("ProductScreen")
        XCTAssertEqual(screens(h).count, 0, "no kind:screen request while its open is queued")
        let id = try XCTUnwrap(h.events.first?.id)
        XCTAssertEqual(queue(h).map { [$0["openId"] as? String, $0["kind"] as? String] }, [[id, "direct"], [id, "screen"]])
    }

    func testFlushWithTheEngineBackSendsTheOpenThenTheNote() throws {
        let h = Harness(FakeEngine(ok), storage: returning())
        h.engine.modes["/v1/open"] = .offline
        h.start(DIRECT)
        h.strait.screenShown("ProductScreen")
        h.engine.modes["/v1/open"] = nil
        let from = h.engine.calls.count
        h.strait.flushOpenReports()
        let id = try XCTUnwrap(h.events.first?.id)
        let sent = h.engine.calls[from...].filter { $0.path == "/v1/open" }.compactMap(\.body)
        XCTAssertEqual(sent.map { [$0["openId"] as? String, $0["kind"] as? String] }, [[id, "direct"], [id, "screen"]])
        XCTAssertEqual(queue(h).count, 0)
    }

    func testFlushWhereTheOpenFailsAgainKeepsTheNoteUnsent() {
        let h = Harness(FakeEngine(ok), storage: returning())
        h.engine.modes["/v1/open"] = .offline
        h.start(DIRECT)
        h.strait.screenShown("ProductScreen")
        // The open gets a 503 again; the note alone would get a 202.
        let engine = h.engine
        engine.onCall["/v1/open"] = { [unowned engine] in
            engine.modes["/v1/open"] = engine.calls.last?.body?["kind"] as? String == "screen" ? nil : .status(503)
        }
        h.strait.flushOpenReports()
        XCTAssertEqual(screens(h).count, 0)
        XCTAssertEqual(queue(h).map { $0["kind"] as? String }, ["direct", "screen"])
    }

    func testANoteQueuedAheadOfItsOpenIsStillHeldBack() {
        let storage = returning()
        storage.setItem(StraitLinks.queueKey, """
        [{"type":"screen","openId":"o-1","kind":"screen","screen":"S","platform":"ios","at":1000000},
         {"openId":"o-1","kind":"direct","route":"app_link","appState":"cold","platform":"ios","matched":true,"firstLaunch":false,"at":1000000}]
        """)
        let h = Harness(FakeEngine(ok), storage: storage)
        h.engine.modes["/v1/open"] = .status(503)
        h.strait.flushOpenReports()
        XCTAssertEqual(screens(h).count, 0)
        XCTAssertEqual(queue(h).count, 2)
    }

    func testOpenSentFineTheNoteIsSentAtOnce() {
        let h = Harness(FakeEngine(ok), storage: returning())
        h.start(DIRECT)
        h.strait.screenShown("ProductScreen")
        XCTAssertEqual(screens(h).count, 1)
        XCTAssertEqual(queue(h).count, 0)
    }

    // R1 second pass (ADR 0013 "In flight counts as pending"): the open is pending until the engine answers it.
    private func noteWhileOpenInFlight(_ code: Int) -> Harness {
        let h = Harness(FakeEngine(ok), storage: returning())
        h.engine.modes["/v1/open"] = .hold(code)
        h.start(DIRECT)
        h.strait.screenShown("ProductScreen")
        XCTAssertEqual(screens(h).count, 0, "no kind:screen request while its open is in flight")
        h.engine.modes["/v1/open"] = nil
        h.engine.releaseHeld()
        return h
    }

    func testOpenInFlightThen2xxTheNoteGoesRightAfterIt() throws {
        let h = noteWhileOpenInFlight(202)
        let id = try XCTUnwrap(h.events.first?.id)
        let sent = h.engine.calls(to: "/v1/open").compactMap(\.body)
        XCTAssertEqual(sent.map { [$0["openId"] as? String, $0["kind"] as? String] }, [[id, "direct"], [id, "screen"]])
        XCTAssertEqual(queue(h).count, 0)
    }

    func testOpenInFlightThen5xxTheNoteIsQueuedBehindTheOpen() {
        let h = noteWhileOpenInFlight(503)
        XCTAssertEqual(screens(h).count, 0)
        XCTAssertEqual(queue(h).map { $0["kind"] as? String }, ["direct", "screen"])
    }

    func testOpenInFlightThen4xxTheNoteMayGo() {
        let h = noteWhileOpenInFlight(400)
        XCTAssertEqual(screens(h).count, 1)
    }

    func testShortLinkANoteMadeWhileTheResolveIsOutWaitsForItsAnswer() {
        let h = Harness(FakeEngine(ok), storage: returning())
        h.start()
        h.engine.modes["/v1/resolve"] = .hold(200)
        h.strait.handle(urlString: "https://links.test/sale")
        h.strait.screenShown("Sale")
        XCTAssertEqual(screens(h).count, 0)
        h.engine.releaseHeld()
        XCTAssertEqual(screens(h).count, 1)
    }

    func testOffOrWaitingForConsentSendsAndKeepsNothing() {
        let h = Harness(FakeEngine(ok), storage: returning(), waitForConsent: true)
        h.start(DIRECT)
        h.strait.screenShown("ProductScreen")
        h.strait.setEnabled(true)
        h.strait.screenShown("ProductScreen") // the open came while pending: no link open was reported
        XCTAssertEqual(screens(h).count, 0)

        let b = Harness(FakeEngine(ok), storage: returning())
        b.start(DIRECT)
        b.strait.setEnabled(false)
        b.strait.screenShown("ProductScreen")
        b.strait.setEnabled(true)
        b.strait.screenShown("ProductScreen") // opting out forgot the open
        XCTAssertEqual(screens(b).count, 0)
        XCTAssertFalse((b.storage.getItem(StraitLinks.queueKey) ?? "").contains("screen"))
    }
}
