import Foundation

struct MeterReading: Codable, Equatable, Identifiable {
    let id: Int
    let text: String
    let unit: String
    let appendReturn: Bool
}

// The containing app is the only writer. A bounded batch lets the extension
// catch up when several BLE notifications arrive between keyboard updates.
struct ReadingLog: Codable {
    static let capacity = 128
    var generation = UUID()
    private(set) var readings: [MeterReading] = []

    mutating func append(text: String, unit: String, appendReturn: Bool) {
        let next = (readings.last?.id ?? 0) + 1
        readings.append(MeterReading(id: next, text: text, unit: unit, appendReturn: appendReturn))
        if readings.count > Self.capacity { readings.removeFirst(readings.count - Self.capacity) }
    }
}

struct ReadingCursor {
    private var generation: UUID?
    private var sequence = 0

    // A newly visible keyboard starts at the end of the current log. Explicit
    // Insert Latest may still insert the last reading, including an older one.
    mutating func pending(in log: ReadingLog) -> [MeterReading] {
        let isSameLog = generation == log.generation
        let previous = sequence
        generation = log.generation
        sequence = log.readings.last?.id ?? 0
        return isSameLog ? log.readings.filter { $0.id > previous } : []
    }
}

struct ReadingStore {
    let file: URL

    static func forAppGroup() throws -> Self {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "MeterAppGroup") as? String,
              let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group) else {
            throw MeterError("The app and keyboard need the same signed App Group.")
        }
        return ReadingStore(file: container.appendingPathComponent("meter-readings.json"))
    }

    func read() throws -> ReadingLog? {
        do { return try JSONDecoder().decode(ReadingLog.self, from: Data(contentsOf: file)) }
        catch let error as CocoaError where error.code == .fileReadNoSuchFile { return nil }
    }

    func write(_ log: ReadingLog) throws {
        #if os(iOS)
        try JSONEncoder().encode(log).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try JSONEncoder().encode(log).write(to: file, options: .atomic)
        #endif
    }
}
