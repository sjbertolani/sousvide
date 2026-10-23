import XCTest
@testable import JouleCore

final class JouleCoreTests: XCTestCase {
    func hex(_ text: String) -> Data {
        var result = Data(); var index = text.startIndex
        while index < text.endIndex {
            let end = text.index(index, offsetBy: 2)
            result.append(UInt8(text[index..<end], radix: 16)!); index = end
        }
        return result
    }

    func testIdentityMatchesVerifiedWireShape() throws {
        XCTAssertEqual(try Command.identify.encode(handle: 0x12345678), hex("0d785634122a003200c20900"))
    }
    func testManualStartPreservesExplicitZeroAndConcurrency() throws {
        XCTAssertEqual(try Command.start(celsius: 30, feed: 1, sequence: 2).encode(handle: 0x12345678),
                       hex("0d785634122a00320092030d0a070d0000f041280010011802"))
    }
    func testUpdateAndStopMatchHardwareTestPackets() throws {
        XCTAssertEqual(try Command.update(celsius: 29).encode(handle: 0x12345678), hex("0d785634122a003200a20307150000e8412001"))
        XCTAssertEqual(try Command.stop(feed: 1, sequence: 2).encode(handle: 0x12345678), hex("0d785634122a003200e2030410011802"))
    }
    func testRejectsNonFiniteAndOutOfRangeTargets() {
        for value: Float in [.nan, .infinity, 19, 100] {
            XCTAssertThrowsError(try Command.start(celsius: value, feed: 1, sequence: 2).encode(handle: 1))
        }
    }
    func testMissingTelemetryDoesNotBecomeZeroOrIdle() throws {
        let sample = try Telemetry(Wire.decode(hex("5500005642")))
        XCTAssertEqual(sample.bathCelsius, 53.5)
        XCTAssertNil(sample.errorCode); XCTAssertNil(sample.heaterPWM)
        XCTAssertFalse(sample.outputsAreZero)
        XCTAssertEqual(sample.stateLabel, "Status unknown")
        XCTAssertThrowsError(try sample.requireControllable())
    }
    func testNonfiniteSensorDoesNotBecomeValidTemperature() throws {
        let sample = try Telemetry(Wire.decode(hex("550000807f")))
        XCTAssertNil(sample.bathCelsius)
    }
    func testHistoricalEventDoesNotSetLiveError() throws {
        let event = try RecentEvent(Wire.decode(hex("080210041800")))
        XCTAssertEqual(event.label, "Tipped over")
        let sample = try Telemetry(Wire.decode(hex("2000550000c041b00300bd0300000000")))
        XCTAssertEqual(sample.errorCode, 0); XCTAssertTrue(sample.outputsAreZero)
    }
    func testResultAndHandleAreDecodedWithCorrectWireTypes() throws {
        let message = try Envelope(hex("0d78563412ea03020800"))
        XCTAssertEqual(message.handle, 0x12345678)
        try Envelope.requireSuccess(XCTUnwrap(try message.payload(61)))
        XCTAssertThrowsError(try Envelope(hex("0878")))
        XCTAssertThrowsError(try Envelope.requireSuccess(Wire.decode(hex("0808")))) { error in
            XCTAssertEqual(error as? ProtocolError, .deviceResult(8))
        }
    }
    func testDescriptionResultUsesFieldThree() throws {
        let program = try ProgramDescription(Wire.decode(hex("080112050d0000e8411800")))
        XCTAssertEqual(program.targetCelsius, 29)
        XCTAssertThrowsError(try ProgramDescription(Wire.decode(hex("08011808"))))
    }
    func testMalformedAndDuplicateKnownFieldsFail() throws {
        for bytes in ["80", "00", "d2050555", "ffffffffffffffffffff02"] {
            XCTAssertThrowsError(try Wire.decode(hex(bytes)))
        }
        let fields = try Wire.decode(hex("08010802"))
        XCTAssertThrowsError(try fields.integer(1))
    }
    func testFreshnessRejectsOldAndFutureSamples() throws {
        let now = Date()
        XCTAssertFalse(try Telemetry([], at: now.addingTimeInterval(-6)).isFresh(at: now))
        XCTAssertFalse(try Telemetry([], at: now.addingTimeInterval(1)).isFresh(at: now))
        XCTAssertTrue(try Telemetry([], at: now.addingTimeInterval(-1)).isFresh(at: now))
    }
    func testCachedAndOutOfOrderTelemetryCannotRefreshFreshness() throws {
        func sample(_ feed: UInt64, _ sequence: UInt64) throws -> Telemetry {
            try Telemetry(Wire.decode(Wire.integer(1, feed) + Wire.integer(2, sequence)))
        }
        let old = try sample(1, 100)
        XCTAssertFalse(try sample(1, 100).advances(old))
        XCTAssertFalse(try sample(1, 99).advances(old))
        XCTAssertTrue(try sample(1, 101).advances(old))
        XCTAssertTrue(try sample(2, 0).advances(old))
        XCTAssertTrue(try sample(1, 0).advances(sample(1, UInt64(UInt32.max))))
        XCTAssertFalse(try Telemetry([]).advances(old))
    }
}
