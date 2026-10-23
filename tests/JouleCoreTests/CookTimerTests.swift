import XCTest
@testable import JouleCore

final class CookTimerTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func testImmediateTimerIncludesWarmupAndSurvivesRelaunch() throws {
        let timer = try CookTimer(targetCelsius: 54.5, minutes: 90, start: .immediately, now: now)
        XCTAssertEqual(timer.deadline, now.addingTimeInterval(5400))
        let restored = try JSONDecoder().decode(CookTimer.self, from: JSONEncoder().encode(timer))
        XCTAssertEqual(restored, timer)
        XCTAssertEqual(restored.remaining(at: now.addingTimeInterval(1800)), "1:00:00")
        XCTAssertEqual(restored.remaining(at: now.addingTimeInterval(6000)), "Timer finished")
    }

    func testPreheatStartsExactlyOnceFromFreshActiveMatchingTarget() throws {
        var timer = try CookTimer(targetCelsius: 54.5, minutes: 60, start: .atTemperature, now: now)
        XCTAssertNil(timer.deadline)
        XCTAssertFalse(timer.observe(bathCelsius: 25, confirmedTarget: 54.5, fresh: true, active: true, now: now))
        XCTAssertFalse(timer.observe(bathCelsius: 54.5, confirmedTarget: 54.5, fresh: false, active: true, now: now))
        XCTAssertFalse(timer.observe(bathCelsius: 54.5, confirmedTarget: 54.5, fresh: true, active: false, now: now))
        XCTAssertFalse(timer.observe(bathCelsius: 54.5, confirmedTarget: 60, fresh: true, active: true, now: now))
        XCTAssertFalse(timer.observe(bathCelsius: .nan, confirmedTarget: 54.5, fresh: true, active: true, now: now))
        XCTAssertFalse(timer.observe(bathCelsius: 60, confirmedTarget: 54.5, fresh: true, active: true, now: now))
        XCTAssertTrue(timer.observe(bathCelsius: 54.4, confirmedTarget: 54.5, fresh: true, active: true, now: now))
        XCTAssertFalse(timer.observe(bathCelsius: 54.5, confirmedTarget: 54.5, fresh: true, active: true, now: now.addingTimeInterval(10)))
        XCTAssertEqual(timer.deadline, now.addingTimeInterval(3600))
    }

    func testFoodAddedWaitsForExplicitActionAndDoesNotRestart() throws {
        var timer = try CookTimer(targetCelsius: 54.5, minutes: 1.5, start: .foodAdded, now: now)
        XCTAssertFalse(timer.observe(bathCelsius: 54.5, confirmedTarget: 54.5, fresh: true, active: true, now: now))
        XCTAssertTrue(timer.foodWasAdded(now: now))
        XCTAssertFalse(timer.foodWasAdded(now: now.addingTimeInterval(10)))
        XCTAssertEqual(timer.remaining(at: now), "1:30")
    }

    func testDurationBoundsAndNonfiniteInputs() throws {
        for duration: Double in [0, -1, 0.5, 10_081, .nan, .infinity] {
            XCTAssertThrowsError(try CookTimer(targetCelsius: 54.5, minutes: duration, start: .immediately))
        }
        XCTAssertNoThrow(try CookTimer(targetCelsius: 54.5, minutes: 10_080, start: .immediately))
        XCTAssertThrowsError(try CookTimer(targetCelsius: .nan, minutes: 60, start: .immediately))
    }
}
