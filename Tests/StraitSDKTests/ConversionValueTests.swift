import XCTest
@testable import StraitSDK

/// SKAdNetwork / AdAttributionKit conversion values (docs/adr/0003-conversion-values.md, engine ADR 0272): which Apple
/// API runs on which iOS version, range checks, and the completion.
final class ConversionValueTests: XCTestCase {
    private final class FakeBackend: ConversionBackend {
        var osVersion: OperatingSystemVersion?
        var calls: [ConversionCall] = []
        var errors: [Error?] = []
        init(_ v: OperatingSystemVersion?) { osVersion = v }
        func perform(_ call: ConversionCall, completion: @escaping (Error?) -> Void) {
            calls.append(call)
            completion(errors.isEmpty ? nil : errors.removeFirst())
        }
    }
    private struct AppleError: Error {}
    private let saved = StraitLinks.conversionBackend
    override func tearDown() { StraitLinks.conversionBackend = saved }

    private func ios(_ major: Int, _ minor: Int) -> OperatingSystemVersion { OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0) }

    func testWhichAppleCallsRunOnEachIOSVersion() {
        XCTAssertEqual(conversionCalls(fine: 9, coarse: .high, lockWindow: true, ios: ios(18, 0)),
                       [.adAttributionKit(fine: 9, coarse: .high, lock: true), .skanCoarse(fine: 9, coarse: .high, lock: true)])
        XCTAssertEqual(conversionCalls(fine: 9, coarse: .high, lockWindow: false, ios: ios(17, 4)).count, 2)
        XCTAssertEqual(conversionCalls(fine: 9, coarse: .low, lockWindow: false, ios: ios(17, 3)), [.skanCoarse(fine: 9, coarse: .low, lock: false)])
        XCTAssertEqual(conversionCalls(fine: 9, coarse: .low, lockWindow: false, ios: ios(16, 1)), [.skanCoarse(fine: 9, coarse: .low, lock: false)])
        XCTAssertEqual(conversionCalls(fine: 9, coarse: .low, lockWindow: true, ios: ios(16, 0)), [.skanFine(fine: 9)])
        XCTAssertEqual(conversionCalls(fine: 9, coarse: .low, lockWindow: true, ios: ios(15, 4)), [.skanFine(fine: 9)])
        XCTAssertEqual(conversionCalls(fine: 9, coarse: .low, lockWindow: true, ios: ios(15, 3)), [.skanLegacy(fine: 9)])
        XCTAssertEqual(conversionCalls(fine: 9, coarse: .low, lockWindow: true, ios: ios(14, 0)), [.skanLegacy(fine: 9)])
        XCTAssertEqual(conversionCalls(fine: 9, coarse: .low, lockWindow: true, ios: ios(13, 7)), [])
    }

    func testUpdateCallsBothFrameworksAndReportsTheFirstError() {
        let fake = FakeBackend(ios(17, 5))
        StraitLinks.conversionBackend = fake
        var result: Error?? = .none
        StraitLinks.updateConversionValue(42, coarse: .medium, lockWindow: true) { result = .some($0) }
        XCTAssertEqual(fake.calls, [.adAttributionKit(fine: 42, coarse: .medium, lock: true), .skanCoarse(fine: 42, coarse: .medium, lock: true)])
        XCTAssertNotNil(result)
        XCTAssertNil(result!)

        fake.errors = [nil, AppleError()]
        var second: Error?
        StraitLinks.updateConversionValue(1, coarse: .low) { second = $0 }
        XCTAssertTrue(second is AppleError)
    }

    func testOutOfRangeAndUnavailableCallNothing() {
        let fake = FakeBackend(ios(17, 5))
        StraitLinks.conversionBackend = fake
        var e1: Error?, e2: Error?, e3: Error?, e4: Error?
        StraitLinks.updateConversionValue(64, coarse: .low) { e1 = $0 }
        StraitLinks.updateConversionValue(-1, coarse: .low) { e2 = $0 }
        XCTAssertEqual(e1 as? StraitConversionError, .outOfRange)
        XCTAssertEqual(e2 as? StraitConversionError, .outOfRange)
        XCTAssertEqual(fake.calls, [])
        StraitLinks.conversionBackend = FakeBackend(nil) // not iOS
        StraitLinks.updateConversionValue(5, coarse: .low) { e3 = $0 }
        XCTAssertEqual(e3 as? StraitConversionError, .unavailable)
        StraitLinks.conversionBackend = FakeBackend(ios(13, 0))
        StraitLinks.updateConversionValue(5, coarse: .low) { e4 = $0 }
        XCTAssertEqual(e4 as? StraitConversionError, .unavailable)
    }

    func testTheRealBackendOnThisMacIsUnavailable() {
        var e: Error?
        let done = expectation(description: "completion")
        StraitLinks.updateConversionValue(0, coarse: .low) { e = $0; done.fulfill() }
        wait(for: [done], timeout: 1)
        XCTAssertEqual(e as? StraitConversionError, .unavailable)
    }
}
