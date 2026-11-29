import XCTest
@testable import JouleCore

final class ManualCookTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 2_000_000)

    func sample(motor: UInt64? = 0, pwm: Float? = 0, error: UInt64? = 0,
                step: UInt64? = nil, at date: Date? = nil) throws -> Telemetry {
        var data = Wire.integer(1, 7) + Wire.integer(2, 42) + Wire.float(10, 33.6)
        if let motor { data += Wire.integer(54, motor) }
        if let pwm { data += Wire.float(55, pwm) }
        if let error { data += Wire.integer(4, error) }
        if let step { data += Wire.integer(11, step) }
        return try Telemetry(Wire.decode(data), at: date ?? now)
    }

    func testIdleStartUsesFreshConcurrencyEvenWithoutProgramStep() throws {
        let command = try Command.manualCook(celsius: 33.6, sample: sample(), at: now)
        XCTAssertEqual(try command.encode(handle: 1), try Command.start(celsius: 33.6, feed: 7, sequence: 42).encode(handle: 1))
    }

    func testAlreadyRunningAfterLostReplyUpdatesRatherThanStartingTwice() throws {
        let command = try Command.manualCook(celsius: 33.6, sample: sample(motor: 2000, pwm: 40, step: 1), at: now)
        XCTAssertEqual(try command.encode(handle: 1), try Command.update(celsius: 33.6).encode(handle: 1))
    }

    func testHoldingProgramIsUpdatedEvenWhenOutputsMomentarilyZero() throws {
        let command = try Command.manualCook(celsius: 34, sample: sample(step: 4), at: now)
        XCTAssertEqual(try command.encode(handle: 1), try Command.update(celsius: 34).encode(handle: 1))
    }

    func testCachedOrIncompleteStateCannotIssueHeatingCommand() throws {
        XCTAssertThrowsError(try Command.manualCook(celsius: 33.6, sample: sample(at: now.addingTimeInterval(-6)), at: now))
        XCTAssertThrowsError(try Command.manualCook(celsius: 33.6, sample: sample(error: nil), at: now))
        XCTAssertThrowsError(try Command.manualCook(celsius: 33.6, sample: sample(motor: nil, pwm: nil), at: now))
    }

    func testDeviceFaultRemainsBlockingWithVisibleError() throws {
        for reading in [try sample(error: 1), try sample(step: 5)] {
            XCTAssertThrowsError(try Command.manualCook(celsius: 33.6, sample: reading, at: now)) { error in
                XCTAssertTrue(error.localizedDescription.contains("Joule reports"))
            }
        }
    }
}
