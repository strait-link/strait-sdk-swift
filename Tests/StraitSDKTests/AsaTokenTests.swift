import XCTest
@testable import StraitSDK

/// GAP-3 (engine ADR 0264): the AdServices token rides on the /v1/match that records the install, and only there.
final class AsaTokenTests: XCTestCase {
    private static let token = "eyJhdHRyaWJ1dGlvbiI6InRva2VuIn0aBcD1234567890+/="
    private let routes: [String: [String: Any]] = ["/v1/match": ["matched": false], "/v1/open": ["ok": true]]

    func testSentWithTheInstall() {
        var asked = 0
        let h = Harness(FakeEngine(routes), asaToken: { asked += 1; return Self.token })
        h.start()
        XCTAssertEqual(h.engine.calls(to: "/v1/match").first?.body?["asaToken"] as? String, Self.token)
        XCTAssertEqual(asked, 1)
    }

    func testNotSentWithoutOneOrAfterTheFirstLaunch() {
        let none = Harness(FakeEngine(routes))
        none.start()
        XCTAssertNil(none.engine.calls(to: "/v1/match").first?.body?["asaToken"])
        var asked = 0
        let later = Harness(FakeEngine(routes), storage: firstLaunchDone(), asaToken: { asked += 1; return Self.token })
        later.start()
        XCTAssertEqual(later.engine.calls(to: "/v1/match").count, 0)
        XCTAssertEqual(asked, 0)
    }

    func testFieldRule() {
        XCTAssertEqual(asaTokenField(Self.token), Self.token)
        XCTAssertNil(asaTokenField(nil))
        XCTAssertNil(asaTokenField("short"))
        XCTAssertNil(asaTokenField("has a space inside the token text"))
        XCTAssertNil(asaTokenField(String(repeating: "a", count: 4097)))
    }

    private func firstLaunchDone() -> MemoryStorage {
        let s = MemoryStorage()
        s.setItem(StraitLinks.deferredFlag, "1")
        return s
    }
}
