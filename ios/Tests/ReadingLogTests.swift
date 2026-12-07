import XCTest
@testable import MeterCore

final class ReadingLogTests: XCTestCase {
    func testBurstAndKeyboardReopening() {
        var log = ReadingLog(), cursor = ReadingCursor()
        log.append(text: "old", unit: "mm", appendReturn: true)
        XCTAssertTrue(cursor.pending(in: log).isEmpty)
        for value in ["120", "120", "121"] { log.append(text: value, unit: "mm", appendReturn: true) }
        XCTAssertEqual(cursor.pending(in: log).map(\.text), ["120", "120", "121"])
        XCTAssertTrue(cursor.pending(in: log).isEmpty)
        cursor = ReadingCursor()
        XCTAssertTrue(cursor.pending(in: log).isEmpty)
    }

    func testDisabledReadingsAreNotReplayed() {
        var log = ReadingLog(), cursor = ReadingCursor()
        _ = cursor.pending(in: log)
        log.append(text: "1", unit: "mm", appendReturn: false)
        _ = cursor.pending(in: log) // consumed for preview while output is off
        log.append(text: "2", unit: "mm", appendReturn: true)
        XCTAssertEqual(cursor.pending(in: log).map(\.text), ["2"])
    }

    func testBoundedStorageSurvivesProcessRestart() throws {
        let store = ReadingStore(file: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: store.file) }
        XCTAssertNil(try store.read())
        var log = ReadingLog()
        for n in 0...ReadingLog.capacity { log.append(text: String(n), unit: "m", appendReturn: false) }
        try store.write(log)
        let loaded = try XCTUnwrap(store.read())
        XCTAssertEqual(loaded.generation, log.generation)
        XCTAssertEqual(loaded.readings.count, ReadingLog.capacity)
        XCTAssertEqual(loaded.readings.last?.text, String(ReadingLog.capacity))
    }
}
