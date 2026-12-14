import Foundation
#if os(iOS)
import StoreKit
#if canImport(AdAttributionKit)
import AdAttributionKit
#endif
#endif

/// Apple's coarse conversion value (SKAdNetwork 4 / AdAttributionKit), sent when the postback tier is too low for
/// the fine value.
public enum StraitCoarseValue: String, CaseIterable {
    case low, medium, high
}

/// Why a conversion value update was not made.
public enum StraitConversionError: Error, Equatable {
    /// The fine value must be 0 to 63 (6 bits, Apple's range).
    case outOfRange
    /// This device has neither framework (iOS before 14, or not an iPhone / iPad).
    case unavailable
}

/// One Apple call a conversion value update makes (contract: engine ADR 0272, sdk-swift ADR 0003).
enum ConversionCall: Equatable {
    /// AdAttributionKit `Postback.updateConversionValue(_:coarseConversionValue:lockPostback:)`, iOS 17.4+.
    case adAttributionKit(fine: Int, coarse: StraitCoarseValue, lock: Bool)
    /// SKAdNetwork `updatePostbackConversionValue(_:coarseValue:lockWindow:completionHandler:)`, iOS 16.1+.
    case skanCoarse(fine: Int, coarse: StraitCoarseValue, lock: Bool)
    /// SKAdNetwork `updatePostbackConversionValue(_:completionHandler:)`, iOS 15.4 to 16.0 (fine only).
    case skanFine(fine: Int)
    /// SKAdNetwork `updateConversionValue(_:)`, iOS 14.0 to 15.3 (fine only, no callback).
    case skanLegacy(fine: Int)
}

/// The Apple calls for an update on iOS `version`. Apple: "If your framework is integrated with both AdAttributionKit
/// and SKAdNetwork, call APIs from both", so iOS 17.4+ makes both calls.
func conversionCalls(fine: Int, coarse: StraitCoarseValue, lockWindow: Bool, ios version: OperatingSystemVersion) -> [ConversionCall] {
    let v = (version.majorVersion, version.minorVersion)
    let atLeast = { (major: Int, minor: Int) in v.0 > major || (v.0 == major && v.1 >= minor) }
    if atLeast(17, 4) { return [.adAttributionKit(fine: fine, coarse: coarse, lock: lockWindow), .skanCoarse(fine: fine, coarse: coarse, lock: lockWindow)] }
    if atLeast(16, 1) { return [.skanCoarse(fine: fine, coarse: coarse, lock: lockWindow)] }
    if atLeast(15, 4) { return [.skanFine(fine: fine)] }
    if atLeast(14, 0) { return [.skanLegacy(fine: fine)] }
    return []
}

/// Runs one Apple call; the error is Apple's (nil = done). Injected in tests.
protocol ConversionBackend {
    var osVersion: OperatingSystemVersion? { get }
    func perform(_ call: ConversionCall, completion: @escaping (Error?) -> Void)
}

/// The real one: StoreKit / AdAttributionKit on iOS; nothing anywhere else (osVersion nil).
struct AppleConversionBackend: ConversionBackend {
    var osVersion: OperatingSystemVersion? {
        #if os(iOS)
        return ProcessInfo.processInfo.operatingSystemVersion
        #else
        return nil
        #endif
    }

    func perform(_ call: ConversionCall, completion: @escaping (Error?) -> Void) {
        #if os(iOS)
        switch call {
        case let .adAttributionKit(fine, coarse, lock):
            #if canImport(AdAttributionKit)
            if #available(iOS 17.4, *) {
                let c: AdAttributionKit.CoarseConversionValue = coarse == .high ? .high : coarse == .medium ? .medium : .low
                Task {
                    do {
                        try await Postback.updateConversionValue(fine, coarseConversionValue: c, lockPostback: lock)
                        completion(nil)
                    } catch {
                        completion(error)
                    }
                }
                return
            }
            #endif
            completion(StraitConversionError.unavailable)
        case let .skanCoarse(fine, coarse, lock):
            if #available(iOS 16.1, *) {
                let c: SKAdNetwork.CoarseConversionValue = coarse == .high ? .high : coarse == .medium ? .medium : .low
                SKAdNetwork.updatePostbackConversionValue(fine, coarseValue: c, lockWindow: lock) { completion($0) }
            } else {
                completion(StraitConversionError.unavailable)
            }
        case let .skanFine(fine):
            if #available(iOS 15.4, *) {
                SKAdNetwork.updatePostbackConversionValue(fine) { completion($0) }
            } else {
                completion(StraitConversionError.unavailable)
            }
        case let .skanLegacy(fine):
            if #available(iOS 14.0, *) {
                SKAdNetwork.updateConversionValue(fine)
                completion(nil)
            } else {
                completion(StraitConversionError.unavailable)
            }
        }
        #else
        completion(StraitConversionError.unavailable)
        #endif
    }
}

extension StraitLinks {
    /// Where conversion updates go (tests swap it).
    static var conversionBackend: ConversionBackend = AppleConversionBackend()

    /// Set the SKAdNetwork / AdAttributionKit conversion value for this install (iPhone paid-ad measurement).
    ///
    /// `fine` is 0 to 63; `coarse` is what Apple sends when the postback tier is too low for the fine value. Calls
    /// AdAttributionKit (iOS 17.4+) and SKAdNetwork (iOS 16.1+ with coarse value and lock; 15.4 and 14.0 fine only)
    /// as Apple asks for apps measured by both. `lockWindow: true` ends the current conversion window early (Apple
    /// sends the postback sooner). Apple ignores the call when no ad led to this install. Nothing goes to Strait:
    /// the value lives in Apple's postback; the winning copy reaches Strait when your Info.plist names
    /// `https://strait.link` in `NSAdvertisingAttributionReportEndpoint` / `AttributionCopyEndpoint` (engine ADR 0272).
    /// `completion` gets the first error (or nil), on an arbitrary queue.
    public static func updateConversionValue(_ fine: Int, coarse: StraitCoarseValue, lockWindow: Bool = false, completion: ((Error?) -> Void)? = nil) {
        guard (0...63).contains(fine) else { completion?(StraitConversionError.outOfRange); return }
        let backend = conversionBackend
        guard let os = backend.osVersion else { completion?(StraitConversionError.unavailable); return }
        let calls = conversionCalls(fine: fine, coarse: coarse, lockWindow: lockWindow, ios: os)
        guard !calls.isEmpty else { completion?(StraitConversionError.unavailable); return }
        let lock = NSLock()
        var left = calls.count
        var first: Error?
        for call in calls {
            backend.perform(call) { err in
                lock.lock()
                if first == nil, let err = err { first = err }
                left -= 1
                let done = left == 0
                let result = first
                lock.unlock()
                if done { completion?(result) }
            }
        }
    }
}
