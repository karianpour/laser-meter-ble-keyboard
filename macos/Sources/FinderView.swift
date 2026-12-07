import SwiftUI

struct FinderView: View {
    @ObservedObject var session: MeterSession
    @ObservedObject var catalog: ProfileCatalog
    let close: () -> Void
    @State private var selection: UUID?
    @State private var query = ""
    @State private var includeOthers = false
    @State private var editing: MeterProfile?
    @State private var connectingTo: UUID?

    private func profile(_ meter: NearbyMeter) -> MeterProfile? {
        catalog.profile(name: meter.name, identifier: meter.id)
    }

    private var rows: [NearbyMeter] {
        session.nearby.values.filter {
            (includeOthers || profile($0) != nil) &&
            (query.isEmpty || $0.name.localizedCaseInsensitiveContains(query) || $0.id.uuidString.localizedCaseInsensitiveContains(query))
        }.sorted { ($0.title, $0.id.uuidString) < ($1.title, $1.id.uuidString) }
    }

    private var selected: NearbyMeter? { rows.first { $0.id == selection } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                TextField("Filter by name or identifier", text: $query)
                if session.scanning { ProgressView().controlSize(.small) }
                Button(session.scanning ? "Stop Scan" : "Scan Again") {
                    if session.scanning { session.stopScan() } else { session.scan() }
                }
            }
            Table(rows, selection: $selection) {
                TableColumn("Device", value: \.title)
                TableColumn("Profile") { Text(profile($0)?.name ?? "Unsupported") }
                TableColumn("Bluetooth identifier") { Text($0.id.uuidString).font(.caption.monospaced()) }
                    .width(min: 200, ideal: 245)
                TableColumn("Signal") { meter in Text(meter.rssi.map { "\($0) dBm" } ?? "—") }.width(65)
            }
            .overlay {
                if rows.isEmpty {
                    Text(emptyMessage).foregroundStyle(.secondary).allowsHitTesting(false)
                }
            }
            Toggle("Show other nearby devices (\(session.nearby.values.filter { profile($0) == nil }.count))", isOn: $includeOthers)
            if let message = catalog.loadError ?? session.availability ?? session.problem { Text(message).foregroundStyle(.red) }
            HStack {
                Button("Add Profile…") {
                    var row = MeterProfile()
                    if let meter = selected {
                        row.name = meter.name
                        row.match = meter.name.isEmpty ? meter.id.uuidString : meter.name
                    }
                    editing = row
                }.disabled(catalog.loadError != nil)
                Spacer()
                if session.phase == .connecting { Text(session.status).foregroundStyle(.secondary) }
                Button("Close", action: close).keyboardShortcut(.cancelAction)
                Button("Connect") {
                    guard let meter = selected else { return }
                    connectingTo = meter.id
                    session.connect(meter)
                }
                .keyboardShortcut(.defaultAction)
                .disabled(selected.flatMap(profile) == nil || session.phase == .connecting || session.phase == .disconnecting)
            }
        }
        .padding().frame(minWidth: 735, minHeight: 340)
        .sheet(item: $editing) { row in ProfileEditor(catalog: catalog, draft: row) { _ in } }
        .onChange(of: session.phase) { phase in
            if phase == .ready, let connectingTo, session.lastMeter?.id == connectingTo { close() }
        }
    }

    private var emptyMessage: String {
        if !query.isEmpty { return "No devices match this filter." }
        if session.availability != nil { return "Bluetooth unavailable" }
        if session.scanning { return "Searching for nearby meters…" }
        return session.nearby.isEmpty ? "No devices found" : "Devices found, but no supported meters"
    }
}

struct ScanDurationView: View {
    @ObservedObject var session: MeterSession
    let close: () -> Void
    @State var seconds: String
    private var duration: Double? {
        guard let value = Double(seconds), value.isFinite, value > 0 else { return nil }
        return value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            TextField("Scan duration in seconds", text: $seconds)
            HStack {
                Spacer()
                Button("Cancel", action: close).keyboardShortcut(.cancelAction)
                Button("Save") {
                    if let duration { session.scanSeconds = duration; close() }
                }.disabled(duration == nil).keyboardShortcut(.defaultAction)
            }
        }.padding().frame(width: 300)
    }
}
