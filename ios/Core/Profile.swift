import Foundation

struct MeterError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum MeasurementDecoder: String, Codable, CaseIterable {
    case tlm, float32, bosch, decimal

    var title: String {
        switch self {
        case .tlm: return "TLM <DT…> metres"
        case .float32: return "Float32 metres (little-endian)"
        case .bosch: return "Bosch GLM 50 C distance"
        case .decimal: return "Decimal text in metres"
        }
    }

    /// A nil reading is an unrelated notification, such as a Bosch acknowledgment.
    func metres(from data: Data) throws -> Double? {
        let bytes = Array(data)
        let value: Double?
        switch self {
        case .tlm, .decimal:
            var text = String(data: data, encoding: .ascii)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if self == .tlm {
                guard text.hasPrefix("<DT"), text.hasSuffix(">") else { throw MeterError("Invalid TLM distance packet.") }
                text = String(text.dropFirst(3).dropLast())
            }
            value = Double(text)
        case .float32, .bosch:
            var offset = 0
            if self == .bosch {
                guard bytes.starts(with: [0xc0, 0x55, 0x10, 0x06]) else { return nil }
                guard bytes.count == 20 else { throw MeterError("Incomplete Bosch distance packet.") }
                offset = 7
            }
            guard bytes.count >= offset + 4 else { throw MeterError("Incomplete Float32 distance.") }
            let bits = bytes[offset..<offset+4].enumerated().reduce(UInt32(0)) { result, byte in
                result | UInt32(byte.element) << (8 * byte.offset)
            }
            value = Double(Float(bitPattern: bits))
        }
        guard let value, value.isFinite, value >= 0 else { throw MeterError("Invalid distance value.") }
        return value
    }
}

enum OutputUnit: String, CaseIterable {
    case mm, m

    func formatted(_ metres: Double) throws -> String {
        guard metres.isFinite, metres >= 0 else { throw MeterError("Invalid distance value.") }
        if self == .mm {
            guard let mm = Int64(exactly: (metres * 1000).rounded()) else {
                throw MeterError("Distance is too large to format.")
            }
            return String(mm)
        }
        return String(format: "%.3f", locale: Locale(identifier: "en_US_POSIX"), metres == 0 ? 0 : metres)
    }
}

struct MeterProfile: Identifiable, Codable, Equatable {
    var id = UUID().uuidString
    var name = ""
    var match = ""
    var service = ""
    var characteristic = ""
    var decoder = MeasurementDecoder.decimal
    var startCommand = ""

    func matches(_ value: String) -> Bool {
        !match.isEmpty && match.caseInsensitiveCompare(value.trimmingCharacters(in: .whitespacesAndNewlines)) == .orderedSame
    }

    func commandBytes() throws -> Data {
        let hex = startCommand.filter { !$0.isWhitespace }
        guard hex.count.isMultiple(of: 2), hex.utf8.allSatisfy(Self.isHex) else {
            throw MeterError("Use pairs of hexadecimal digits for the start command.")
        }
        var result = Data()
        var index = hex.startIndex
        while index < hex.endIndex {
            let end = hex.index(index, offsetBy: 2)
            result.append(UInt8(hex[index..<end], radix: 16)!)
            index = end
        }
        return result
    }

    func validated(among profiles: [Self]) throws -> Self {
        var row = self
        for key in [\Self.name, \.match, \.service, \.characteristic, \.startCommand] {
            row[keyPath: key] = row[keyPath: key].trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !row.name.isEmpty, !row.match.isEmpty else { throw MeterError("Enter a display name and an advertised name or device identifier.") }
        guard !profiles.contains(where: { $0.id != row.id && $0.matches(row.match) }) else {
            throw MeterError("A profile already matches this advertised name or identifier.")
        }
        for uuid in [row.service, row.characteristic] {
            guard UUID(uuidString: uuid) != nil || ([4, 8].contains(uuid.utf8.count) && uuid.utf8.allSatisfy(Self.isHex)) else {
                throw MeterError("Enter a valid Bluetooth UUID for both the service and characteristic.")
            }
        }
        _ = try row.commandBytes()
        return row
    }

    private static func isHex(_ byte: UInt8) -> Bool {
        (48...57).contains(byte) || (65...70).contains(byte) || (97...102).contains(byte)
    }
}
