import Foundation

public enum ProtocolError: Error, LocalizedError, Equatable {
    case malformed(String)
    case deviceResult(UInt32)
    case invalidTemperature
    case unavailable(String)

    public var errorDescription: String? {
        switch self {
        case .malformed(let reason): return "Unrecognized cooker message: \(reason)"
        case .deviceResult(let code): return "The cooker rejected the request (code \(code))."
        case .invalidTemperature: return "Enter a finite temperature within the supported range."
        case .unavailable(let reason): return reason
        }
    }
}

public enum WireValue: Equatable {
    case integer(UInt64), fixed32(UInt32), fixed64(UInt64), bytes(Data)
}

public struct WireField: Equatable {
    public let number: Int
    public let value: WireValue
    public init(_ number: Int, _ value: WireValue) { self.number = number; self.value = value }
}

public enum Wire {
    public static func varint(_ value: UInt64) -> Data {
        var value = value
        var bytes = Data()
        while value >= 128 { bytes.append(UInt8(value & 127) | 128); value >>= 7 }
        bytes.append(UInt8(value))
        return bytes
    }

    public static func integer(_ number: Int, _ value: UInt64) -> Data {
        varint(UInt64(number << 3)) + varint(value)
    }

    public static func fixed32(_ number: Int, _ value: UInt32) -> Data {
        var bytes = varint(UInt64(number << 3 | 5))
        for shift in stride(from: 0, to: 32, by: 8) { bytes.append(UInt8(truncatingIfNeeded: value >> shift)) }
        return bytes
    }

    public static func float(_ number: Int, _ value: Float) -> Data { fixed32(number, value.bitPattern) }

    public static func bytes(_ number: Int, _ value: Data) -> Data {
        varint(UInt64(number << 3 | 2)) + varint(UInt64(value.count)) + value
    }

    public static func decode(_ data: Data) throws -> [WireField] {
        guard data.count <= 65_536 else { throw ProtocolError.malformed("message too large") }
        let bytes = Array(data)
        var position = 0
        func readVarint() throws -> UInt64 {
            var result: UInt64 = 0
            for shift in stride(from: 0, through: 63, by: 7) {
                guard position < bytes.count else { throw ProtocolError.malformed("truncated varint") }
                let byte = bytes[position]; position += 1
                guard shift < 63 || byte <= 1 else { throw ProtocolError.malformed("varint overflow") }
                result |= UInt64(byte & 127) << shift
                if byte & 128 == 0 { return result }
            }
            throw ProtocolError.malformed("varint overflow")
        }
        func readBytes(_ count: Int) throws -> Data {
            guard count >= 0, count <= bytes.count - position else { throw ProtocolError.malformed("truncated field") }
            defer { position += count }
            return Data(bytes[position ..< position + count])
        }
        func littleEndian(_ count: Int) throws -> UInt64 {
            try readBytes(count).enumerated().reduce(0) { $0 | UInt64($1.element) << ($1.offset * 8) }
        }
        var fields: [WireField] = []
        while position < bytes.count {
            let tag = try readVarint()
            guard tag >> 3 > 0, tag >> 3 < (1 << 29) else { throw ProtocolError.malformed("invalid field number") }
            let number = Int(tag >> 3)
            let value: WireValue
            switch tag & 7 {
            case 0: value = .integer(try readVarint())
            case 1: value = .fixed64(try littleEndian(8))
            case 2:
                let length = try readVarint()
                guard length <= UInt64(bytes.count - position) else { throw ProtocolError.malformed("invalid byte length") }
                value = .bytes(try readBytes(Int(length)))
            case 5: value = .fixed32(UInt32(try littleEndian(4)))
            default: throw ProtocolError.malformed("unsupported wire type")
            }
            fields.append(WireField(number, value))
        }
        return fields
    }
}

public extension Array where Element == WireField {
    func unique(_ number: Int) throws -> WireValue? {
        let values = filter { $0.number == number }
        guard values.count <= 1 else { throw ProtocolError.malformed("duplicate field \(number)") }
        return values.first?.value
    }
    func integer(_ number: Int) throws -> UInt64? {
        guard let value = try unique(number) else { return nil }
        guard case .integer(let result) = value else { throw ProtocolError.malformed("field \(number) is not an integer") }
        return result
    }
    func data(_ number: Int) throws -> Data? {
        guard let value = try unique(number) else { return nil }
        guard case .bytes(let result) = value else { throw ProtocolError.malformed("field \(number) is not bytes") }
        return result
    }
    func string(_ number: Int) throws -> String? {
        guard let bytes = try data(number) else { return nil }
        guard let text = String(data: bytes, encoding: .utf8) else { throw ProtocolError.malformed("invalid UTF-8") }
        return text
    }
    func finiteFloat(_ number: Int) throws -> Float? {
        guard let value = try unique(number) else { return nil }
        guard case .fixed32(let bits) = value else { throw ProtocolError.malformed("field \(number) is not float32") }
        let result = Float(bitPattern: bits)
        return result.isFinite ? result : nil
    }
}
