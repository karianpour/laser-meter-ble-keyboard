import Foundation
import Combine

final class ProfileCatalog: ObservableObject {
    @Published private(set) var profiles: [MeterProfile] = []
    @Published private(set) var loadError: String?
    private var builtInIDs = Set<String>()
    private let file: URL

    init(file: URL? = nil) {
        self.file = file ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Laser Meter Keyboard/profiles.json")
        do {
            #if SWIFT_PACKAGE
            let bundle = Bundle.module
            #else
            let bundle = Bundle.main
            #endif
            guard let url = bundle.url(forResource: "profiles", withExtension: "json") else {
                throw MeterError("The bundled device table is missing.")
            }
            profiles = try Self.read(url, alongside: [])
            builtInIDs = Set(profiles.map(\.id))
            do {
                profiles += try Self.read(self.file, alongside: profiles)
            } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                // A new installation has only the bundled profiles.
            }
        } catch {
            loadError = "Could not load device profiles. \(error.localizedDescription)"
        }
    }

    private static func read(_ url: URL, alongside existing: [MeterProfile]) throws -> [MeterProfile] {
        let rows = try JSONDecoder().decode([MeterProfile].self, from: Data(contentsOf: url))
        var accepted = existing
        for row in rows {
            guard !accepted.contains(where: { $0.id == row.id }) else { throw MeterError("Duplicate profile identifier.") }
            accepted.append(try row.validated(among: accepted))
        }
        return Array(accepted.dropFirst(existing.count))
    }

    func isBuiltIn(_ id: String) -> Bool { builtInIDs.contains(id) }

    func profile(name: String, identifier: UUID) -> MeterProfile? {
        profiles.first { $0.matches(identifier.uuidString) } ?? profiles.first { $0.matches(name) }
    }

    func save(_ profile: MeterProfile) throws {
        let row = try profile.validated(among: profiles)
        var updated = profiles
        if let index = updated.firstIndex(where: { $0.id == row.id }) { updated[index] = row }
        else { updated.append(row) }
        try commit(updated, modifying: row.id)
    }

    func remove(_ id: String) throws {
        try commit(profiles.filter { $0.id != id }, modifying: id)
    }

    private func commit(_ updated: [MeterProfile], modifying id: String) throws {
        if let loadError { throw MeterError(loadError) }
        guard !isBuiltIn(id) else { throw MeterError("Built-in profiles are read-only. Add a profile using this one as a template.") }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(updated.filter { !isBuiltIn($0.id) }).write(to: file, options: .atomic)
        profiles = updated
    }
}
