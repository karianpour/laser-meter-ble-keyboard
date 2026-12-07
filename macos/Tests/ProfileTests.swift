import XCTest

final class ProfileTests: XCTestCase {
    private var directory: URL!
    private var file: URL { directory.appendingPathComponent("profiles.json") }
    private func load() -> ProfileCatalog { ProfileCatalog(bundle: Bundle(for: Self.self), file: file) }

    override func setUp() {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
    }

    func testBuiltInReadings() throws {
        let catalog = load()
        XCTAssertNil(catalog.loadError)
        XCTAssertEqual(catalog.profiles.count, 3)
        let id = UUID()
        let tlm = try XCTUnwrap(catalog.profile(name: " tlm165s ", identifier: id))
        XCTAssertEqual(try tlm.decoder.metres(from: Data("<DT1.2345>".utf8)), 1.2345)
        let leica = try XCTUnwrap(catalog.profile(name: "DISTO 24252842", identifier: id))
        XCTAssertEqual(try leica.decoder.metres(from: Data([0, 0, 128, 63])), 1)
        let bosch = try XCTUnwrap(catalog.profile(name: "Bosch GLM50C x5641", identifier: id))
        XCTAssertEqual(try bosch.commandBytes(), Data([0xc0, 0x55, 2, 1, 0, 0x1a]))
        let packet = Data([0xc0, 0x55, 0x10, 6, 8, 0x54, 5, 0x6f, 0x81, 4, 0x3f] + Array(repeating: 0, count: 9))
        XCTAssertEqual(try XCTUnwrap(bosch.decoder.metres(from: packet)), 0.5176, accuracy: 0.0001)
        XCTAssertNil(try bosch.decoder.metres(from: Data([0xc0, 0x55, 0x10, 0x12])))
        XCTAssertThrowsError(try bosch.decoder.metres(from: packet.prefix(11)))
        XCTAssertThrowsError(try tlm.decoder.metres(from: Data("<DTnan>".utf8)))
        XCTAssertThrowsError(try leica.decoder.metres(from: Data([0, 0])))
        XCTAssertThrowsError(try MeasurementDecoder.decimal.metres(from: Data("-1".utf8)))
        XCTAssertEqual(try OutputUnit.mm.formatted(1.2345), "1235")
        XCTAssertEqual(try OutputUnit.m.formatted(1.2), "1.200")
    }

    func testCustomProfileLifecycleAndMatching() throws {
        let catalog = load()
        var custom = try XCTUnwrap(catalog.profiles.first)
        XCTAssertThrowsError(try catalog.remove(custom.id))
        XCTAssertThrowsError(try catalog.save(custom))
        custom.id = UUID().uuidString
        custom.match = " tLm165s "
        XCTAssertThrowsError(try catalog.save(custom))
        let identifier = UUID()
        custom.name = "My meter"
        custom.match = identifier.uuidString
        custom.service = "cafe"
        custom.characteristic = "fff2"
        custom.decoder = .decimal
        try catalog.save(custom)
        let reopened = load()
        XCTAssertEqual(reopened.profile(name: "", identifier: identifier), custom)
        XCTAssertEqual(try custom.decoder.metres(from: Data("1.234\r\n".utf8)), 1.234)
        custom.match = "Meter B"
        try reopened.save(custom)
        XCTAssertEqual(load().profile(name: "meter b ", identifier: UUID()), custom)
        try reopened.remove(custom.id)
        XCTAssertEqual(load().profiles.count, 3)
    }

    func testInvalidProfileAndDamagedStorage() throws {
        let catalog = load()
        var row = MeterProfile(name: "Meter B", match: "B", service: "123", characteristic: "fff2")
        XCTAssertThrowsError(try catalog.save(row))
        row.service = "CAFE"
        row.startCommand = "0X"
        XCTAssertThrowsError(try catalog.save(row))
        row.startCommand = "a"
        XCTAssertThrowsError(try catalog.save(row))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("invalid".utf8).write(to: file)
        let damaged = load()
        XCTAssertNotNil(damaged.loadError)
        XCTAssertEqual(damaged.profiles.count, 3)
        row.startCommand = ""
        XCTAssertThrowsError(try damaged.save(row))
        XCTAssertEqual(try Data(contentsOf: file), Data("invalid".utf8))
    }
}
