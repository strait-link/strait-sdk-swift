import XCTest
@testable import StraitSDK

/// Contract B33 (shared-spec ADR 0017, engine ADR 0271): setPushToken for uninstall tracking.
/// Port of sdk-react-native/test/push-token.test.ts.
final class PushTokenTests: XCTestCase {
    private let day = 86_400_000.0
    private let tap = "7b0c6a7e-3d1f-4b7a-9c2e-1f0a2b3c4d5e"
    private let apns = String(repeating: "ab", count: 32)
    private let routes: [String: [String: Any]] = ["/v1/push-token": ["ok": true, "recorded": true]]

    private func pushes(_ h: Harness) -> [[String: Any]] {
        h.engine.calls.filter { $0.path == "/v1/push-token" }.map { $0.body ?? [:] }
    }

    func testSendsOnceWithInstallTapAgainAfterADayAndANewTokenCarriesTheOld() {
        let h = Harness(FakeEngine(routes), appVersion: "2.1.0")
        let t0 = h.clock.t
        h.storage.setItem(StraitLinks.installTapKey, installTapValue(tap, at: t0 - day))
        h.strait.setPushToken(Data(repeating: 0xab, count: 32))
        h.strait.setPushToken(apns)
        XCTAssertEqual(pushes(h).count, 1)
        let b = pushes(h)[0]
        XCTAssertEqual(b["token"] as? String, apns)
        XCTAssertEqual(b["platform"] as? String, "ios")
        XCTAssertEqual(b["clickId"] as? String, tap)
        XCTAssertEqual(b["appVersion"] as? String, "2.1.0")
        XCTAssertNil(b["previousToken"])
        XCTAssertEqual(h.storage.getItem(StraitLinks.pushTokenKey), pushTokenValue(apns, at: t0))
        h.clock.t += day - 1
        h.strait.setPushToken(apns)
        XCTAssertEqual(pushes(h).count, 1)
        h.clock.t += 1
        h.strait.setPushToken(apns)
        XCTAssertEqual(pushes(h).count, 2)
        h.strait.setPushToken(String(repeating: "cd", count: 32))
        XCTAssertEqual(pushes(h)[2]["previousToken"] as? String, apns)
    }

    func testAFailedSendIsNotRememberedAndNoInstallTapMeansNoClickId() {
        let e = FakeEngine(routes)
        e.modes["/v1/push-token"] = .status(503)
        let h = Harness(e)
        h.strait.setPushToken(apns)
        h.strait.setPushToken(apns)
        XCTAssertEqual(pushes(h).count, 2)
        XCTAssertNil(pushes(h)[0]["clickId"])
        XCTAssertNil(h.storage.getItem(StraitLinks.pushTokenKey))
    }

    func testOptingOutForgetsTheTokenOnceAndSendsNothingAfter() {
        let h = Harness(FakeEngine(routes))
        h.strait.setPushToken(apns)
        h.strait.setEnabled(false)
        let forget = pushes(h)[1]
        XCTAssertEqual(Set(forget.keys), ["publishableKey", "platform", "token", "forget"])
        XCTAssertEqual(forget["forget"] as? Bool, true)
        XCTAssertEqual(h.storage.getItem(StraitLinks.pushTokenKey), "")
        h.strait.setPushToken(apns)
        h.strait.setEnabled(false)
        XCTAssertEqual(pushes(h).count, 2)
    }

    func testBlankTokensAndOtherPlatformsSendNothing() {
        let other = Harness(FakeEngine(routes), platform: "other")
        other.strait.setPushToken(apns)
        let blank = Harness(FakeEngine(routes))
        blank.strait.setPushToken("  ")
        XCTAssertEqual(pushes(other).count + pushes(blank).count, 0)
    }

    func testPushTokenDueAndIsUninstallCheck() {
        let t0 = 1_800_000_000_000.0
        XCTAssertTrue(pushTokenDue(nil, token: apns, now: t0) == (true, nil))
        XCTAssertTrue(pushTokenDue("not json", token: apns, now: t0) == (true, nil))
        XCTAssertFalse(pushTokenDue(pushTokenValue(apns, at: t0), token: apns, now: t0 + 1).send)
        XCTAssertTrue(pushTokenDue(pushTokenValue(apns, at: t0), token: apns, now: t0 - 1).send)
        XCTAssertTrue(pushTokenDue(pushTokenValue("old", at: t0), token: apns, now: t0) == (true, "old"))
        XCTAssertEqual(apnsTokenHex(Data([0x00, 0x0f, 0xff])), "000fff")
        XCTAssertTrue(StraitLinks.isUninstallCheck(["strait_uninstall_check": 1, "aps": ["content-available": 1]]))
        XCTAssertFalse(StraitLinks.isUninstallCheck(["aps": ["alert": "Sale"]]))
        XCTAssertFalse(StraitLinks.isUninstallCheck(nil))
    }
}
