import Foundation

public enum Command {
    case identify, pair, cancelPair, authenticate(Data), beginFeed, keepAlive, limits, recentEvents
    case describe(feed: UInt64)
    case start(celsius: Float, feed: UInt64, sequence: UInt64)
    case update(celsius: Float)
    case stop(feed: UInt64?, sequence: UInt64?)

    /// Decide only from a new, complete reading, including after a lost command reply.
    /// A running program receives an update; it must never receive a duplicate start.
    public static func manualCook(celsius: Float, sample: Telemetry, at now: Date = Date()) throws -> Command {
        guard celsius.isFinite, (20...99).contains(celsius) else { throw ProtocolError.invalidTemperature }
        try sample.requireControllable(at: now)
        if sample.isActive { return .update(celsius: celsius) }
        guard sample.outputsAreZero, let feed = sample.feedID, let sequence = sample.sequence else {
            throw ProtocolError.unavailable("The cooker has not reported an idle state. Refresh status and try again.")
        }
        return .start(celsius: celsius, feed: feed, sequence: sequence)
    }

    public var replyField: Int? {
        switch self {
        case .identify: return 153
        case .pair: return 121
        case .cancelPair: return 126
        case .authenticate: return 131
        case .beginFeed: return 71
        case .keepAlive: return nil
        case .limits: return 181
        case .recentEvents: return 93
        case .describe: return 96
        case .start: return 51
        case .update: return 53
        case .stop: return 61
        }
    }

    public func encode(handle: UInt32) throws -> Data {
        let number: Int
        let body: Data
        func temperature(_ value: Float) throws {
            guard value.isFinite, (20...99).contains(value) else { throw ProtocolError.invalidTemperature }
        }
        switch self {
        case .identify: number = 152; body = Data()
        case .pair: number = 120; body = Data()
        case .cancelPair: number = 125; body = Data()
        case .authenticate(let key):
            guard !key.isEmpty, key.count <= 256 else { throw ProtocolError.malformed("invalid local key") }
            number = 130; body = Wire.bytes(1, key)
        case .beginFeed: number = 70; body = Wire.integer(1, 1)
        case .keepAlive: number = 72; body = Data()
        case .limits: number = 180; body = Data()
        case .recentEvents: number = 92; body = Data()
        case .describe(let feed): number = 95; body = Wire.integer(1, feed)
        case .start(let value, let feed, let sequence):
            try temperature(value)
            number = 50
            let program = Wire.float(1, value) + Wire.integer(5, 0)
            body = Wire.bytes(1, program) + Wire.integer(2, feed) + Wire.integer(3, sequence)
        case .update(let value):
            try temperature(value)
            number = 52; body = Wire.float(2, value) + Wire.integer(4, 1)
        case .stop(let feed, let sequence):
            number = 60
            body = (feed.map { Wire.integer(2, $0) } ?? Data()) + (sequence.map { Wire.integer(3, $0) } ?? Data())
        }
        return Wire.fixed32(1, handle) + Wire.bytes(5, Data()) + Wire.bytes(6, Data()) + Wire.bytes(number, body)
    }
}

public struct Envelope {
    public let handle: UInt32?
    public let fields: [WireField]
    public init(_ data: Data) throws {
        fields = try Wire.decode(data)
        if let value = try fields.unique(1) {
            guard case .fixed32(let bits) = value else { throw ProtocolError.malformed("invalid request handle") }
            handle = bits
        } else { handle = nil }
    }
    public func payload(_ number: Int) throws -> [WireField]? {
        try fields.data(number).map { try Wire.decode($0) }
    }
    public static func requireSuccess(_ body: [WireField], resultField: Int = 1) throws {
        let result = try body.integer(resultField) ?? 0 // proto2 optional enum default
        guard result == 0 else { throw ProtocolError.deviceResult(UInt32(clamping: result)) }
    }
}

public struct Identity: Equatable {
    public var name: String
    public var hardware: String?
    public var hostFirmware: String?
    public var espFirmware: String?
    public var apiVersion: UInt64?
    public init(_ fields: [WireField]) throws {
        name = try fields.string(1) ?? "Joule"
        hardware = try fields.string(3)
        hostFirmware = try fields.string(8) ?? fields.string(2)
        espFirmware = try fields.string(9)
        apiVersion = try fields.integer(12)
    }
}

public struct Telemetry: Equatable {
    public let feedID: UInt64?
    public let sequence: UInt64?
    public let uptime: UInt64?
    public let bathCelsius: Float?
    public let heaterCelsius: Float?
    public let heaterPWM: Float?
    public let motorRPM: Int32?
    public let errorCode: UInt64?
    public let programStep: UInt64?
    public let receivedAt: Date

    public init(_ fields: [WireField], at date: Date = Date()) throws {
        feedID = try fields.integer(1); sequence = try fields.integer(2); uptime = try fields.integer(3)
        errorCode = try fields.integer(4); programStep = try fields.integer(11)
        bathCelsius = try fields.finiteFloat(10); heaterCelsius = try fields.finiteFloat(50)
        heaterPWM = try fields.finiteFloat(55)
        motorRPM = try fields.integer(54).map { Int32(truncatingIfNeeded: $0) }
        receivedAt = date
    }
    public func isFresh(at now: Date = Date(), within seconds: TimeInterval = 5) -> Bool {
        let age = now.timeIntervalSince(receivedAt)
        return age >= 0 && age <= seconds
    }
    public var outputsAreZero: Bool { motorRPM == 0 && heaterPWM == 0 }
    public func advances(_ previous: Telemetry?) -> Bool {
        guard let feedID, let sequence else { return false }
        guard let previous, previous.feedID == feedID, let oldSequence = previous.sequence else { return true }
        // The stream uses uint32 sequence numbers. Accept forward wrap, not duplicates
        // or late older samples. Re-reading a cached GATT value must not refresh age.
        let distance = UInt32(truncatingIfNeeded: sequence) &- UInt32(truncatingIfNeeded: oldSequence)
        return distance > 0 && distance < 0x80000000
    }
    public var isActive: Bool {
        (motorRPM.map { $0 != 0 } ?? false) || (heaterPWM.map { $0 > 0 } ?? false)
            || programStep.map { (1...4).contains($0) || $0 == 6 } == true
    }
    public var stateLabel: String {
        if let errorCode, errorCode != 0 { return errorCode == 1 ? "Recoverable fault" : "Device fault \(errorCode)" }
        switch programStep {
        case 1: return "Preheating"
        case 2: return "Ready for food"
        case 3: return "Cooking"
        case 4: return "Holding"
        case 5: return "Device error"
        case 6: return "Waiting for update"
        default:
            if outputsAreZero { return "Idle" }
            return isActive ? "Circulating" : "Status unknown"
        }
    }
    public func requireControllable(at now: Date = Date()) throws {
        guard isFresh(at: now) else { throw ProtocolError.unavailable("Waiting for a fresh reading from Joule. Refresh status or reconnect.") }
        guard let errorCode, bathCelsius != nil, feedID != nil, sequence != nil else {
            throw ProtocolError.unavailable("Joule has not returned complete temperature and fault status. Refresh status or reconnect.")
        }
        guard errorCode == 0, programStep != 5 else {
            throw ProtocolError.unavailable("Joule reports \(stateLabel.lowercased()). Check the cooker before starting.")
        }
    }
}

public struct ProgramDescription {
    public let targetCelsius: Float?
    public let containsProgram: Bool
    public init(_ fields: [WireField]) throws {
        try Envelope.requireSuccess(fields, resultField: 3)
        if let bytes = try fields.data(2) {
            targetCelsius = try Wire.decode(bytes).finiteFloat(1)
            containsProgram = !bytes.isEmpty
        } else { targetCelsius = nil; containsProgram = false }
    }
}

public struct RecentEvent: Equatable {
    public let type: UInt64?
    public let reason: UInt64?
    public init(_ fields: [WireField]) throws { type = try fields.integer(1); reason = try fields.integer(2) }
    public var label: String? {
        guard let type, type != 0 else { return nil }
        let labels: [UInt64: String] = [2: "Button pressed", 3: "Low water", 4: "Tipped over", 5: "Overheated", 6: "Power loss", 7: "Heater sensor", 8: "Bath sensor", 9: "Pressure sensor", 10: "Tilt sensor", 11: "Motor fault", 12: "Stuck motor", 13: "Heater fault", 14: "Firmware restart"]
        return reason.map { labels[$0] ?? "Reason \($0)" } ?? "Unknown event"
    }
}
