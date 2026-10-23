import Foundation

/// A phone-local cooking timer. Expiry never implies the appliance stopped.
public struct CookTimer: Codable, Equatable {
    public enum Start: String, Codable, CaseIterable {
        case atTemperature, immediately, foodAdded
    }
    public let targetCelsius: Float
    public let duration: TimeInterval
    public let start: Start
    public private(set) var deadline: Date?

    public init(targetCelsius: Float, minutes: Double, start: Start, now: Date = Date()) throws {
        guard targetCelsius.isFinite, (20...99).contains(targetCelsius),
              minutes.isFinite, (1...10_080).contains(minutes) else {
            throw ProtocolError.malformed("Choose a temperature in range and a duration between 1 minute and 7 days.")
        }
        self.targetCelsius = targetCelsius
        self.duration = minutes * 60
        self.start = start
        self.deadline = start == .immediately ? now.addingTimeInterval(duration) : nil
    }

    /// Only an authenticated, fresh, active sample at the confirmed target may start preheat timing.
    @discardableResult public mutating func observe(bathCelsius: Float?, confirmedTarget: Float?,
                                                    fresh: Bool, active: Bool, now: Date) -> Bool {
        guard deadline == nil, start == .atTemperature, fresh, active,
              let bath = bathCelsius, bath.isFinite,
              let target = confirmedTarget, target.isFinite,
              abs(target - targetCelsius) < 0.01, abs(bath - targetCelsius) <= 0.3 else { return false }
        deadline = now.addingTimeInterval(duration)
        return true
    }

    @discardableResult public mutating func foodWasAdded(now: Date) -> Bool {
        guard deadline == nil, start == .foodAdded else { return false }
        deadline = now.addingTimeInterval(duration)
        return true
    }

    public func remaining(at now: Date) -> String {
        guard let deadline else { return start == .foodAdded ? "Waiting for food" : "Heating to target…" }
        let seconds = max(0, Int(ceil(deadline.timeIntervalSince(now))))
        guard seconds > 0 else { return "Timer finished" }
        return seconds >= 3600
            ? String(format: "%d:%02d:%02d", seconds / 3600, seconds % 3600 / 60, seconds % 60)
            : String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}
