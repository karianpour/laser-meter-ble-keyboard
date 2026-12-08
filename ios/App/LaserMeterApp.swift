import SwiftUI

@main
struct LaserMeterApp: App {
    @StateObject private var session = MeterSession(catalog: ProfileCatalog())

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                MeterHome(session: session, catalog: session.catalog)
            }
        }
    }
}

private struct MeterHome: View {
    @ObservedObject var session: MeterSession
    @ObservedObject var catalog: ProfileCatalog
    @State private var finder = false
    @State private var setup = false

    var body: some View {
        List {
            Section("Meter") {
                Label(session.status, systemImage: session.phase == .ready ? "checkmark.circle.fill" : "ruler")
                Button("Find Meter…") { finder = true }
                if session.phase == .ready || session.phase == .connecting {
                    Button("Disconnect", role: .destructive) { session.disconnect() }
                } else if let last = session.lastMeter {
                    Button("Reconnect to " + last.title) { session.connect(last) }
                }
            }
            Section("Last reading") {
                Text(session.latestReading ?? "Waiting for a measurement")
                    .font(.title2.monospacedDigit())
                if let message = session.outputMessage { Text(message).foregroundStyle(.secondary) }
            }
            Section("Keyboard") {
                Picker("Measurement unit", selection: $session.unit) {
                    Text("Millimetres").tag(OutputUnit.mm)
                    Text("Metres").tag(OutputUnit.m)
                }
                Toggle("Return after reading", isOn: $session.appendReturn)
                Button("Set Up Keyboard…") { setup = true }
            }
            Section {
                NavigationLink("Device Profiles") { ProfilesScreen(catalog: catalog) }
                NavigationLink("About") { AboutScreen() }
            }
        }
        .navigationTitle("Laser Meter")
        .sheet(isPresented: $finder, onDismiss: { session.stopScan() }) {
            NavigationStack { FinderScreen(session: session, catalog: catalog) }
        }
        .sheet(isPresented: $setup) {
            NavigationStack {
                List {
                    Section("Enable once") {
                        Text("In Settings, open General → Keyboard → Keyboards → Add New Keyboard and select Laser Meter.")
                    }
                    Section("Take a measurement") {
                        Text("Connect to your meter here. In Notes or another app, tap a text field and use the globe key to select Laser Meter.")
                        Text("With Auto-insert on, each new reading is entered while the keyboard is visible. Turn it off to use Insert Latest.")
                    }
                }
                .navigationTitle("Keyboard Setup")
                .toolbar { Button("Done") { setup = false } }
            }
        }
    }
}

private struct AboutScreen: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Image("BGDLogo")
                    .renderingMode(.original)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: 252)
                    .padding(24)
                    .frame(maxWidth: .infinity)
                    .background(Color.white)
                    .accessibilityLabel("Bruce Goldsmith Design")
                Divider()
                VStack(spacing: 12) {
                    Text("Laser Meter Keyboard")
                        .font(.title2.bold())
                        .accessibilityAddTraits(.isHeader)
                    Text("Created and maintained by Bruce Goldsmith Design.")
                    VStack(spacing: 4) {
                        Text("Developers")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        Text("Kayvan Arianpour")
                        Text("Gunnar Goldsmith")
                    }
                    Link("www.flybgd.com", destination: URL(string: "https://www.flybgd.com/")!)
                        .frame(minHeight: 44)
                }
                .multilineTextAlignment(.center)
                .padding()
            }
        }
        .navigationTitle("About")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct FinderScreen: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var session: MeterSession
    @ObservedObject var catalog: ProfileCatalog
    @State private var query = ""
    @State private var showOthers = false
    @State private var requested: UUID?
    @State private var adding: MeterProfile?

    var body: some View {
        let meters = session.nearby.values.filter {
            query.isEmpty || $0.title.localizedCaseInsensitiveContains(query) || $0.id.uuidString.localizedCaseInsensitiveContains(query)
        }.sorted { ($0.title, $0.id.uuidString) < ($1.title, $1.id.uuidString) }
        List {
            Section {
                HStack {
                    if session.scanning { ProgressView() }
                    Text(session.status)
                }
                if session.phase == .ready || session.phase == .idle {
                    Button(session.scanning ? "Stop Scan" : "Scan Again") {
                        if session.scanning { session.stopScan() } else { session.scan() }
                    }
                }
            }
            Section("Nearby meters") {
                if !meters.contains(where: { catalog.profile(name: $0.name, identifier: $0.id) != nil }) {
                    Text(session.scanning ? "Searching…" : "No matching meters found").foregroundStyle(.secondary)
                }
                ForEach(meters.filter { catalog.profile(name: $0.name, identifier: $0.id) != nil }) { meter in
                    Button {
                        requested = meter.id
                        session.connect(meter)
                    } label: { row(meter) }
                    .disabled(session.phase == .connecting || session.phase == .disconnecting)
                }
            }
            Section {
                DisclosureGroup("Other Bluetooth devices", isExpanded: $showOthers) {
                    ForEach(meters.filter { catalog.profile(name: $0.name, identifier: $0.id) == nil }) { meter in
                        Button {
                            adding = MeterProfile(name: meter.title, match: meter.name.isEmpty ? meter.id.uuidString : meter.name)
                        } label: { row(meter) }
                    }
                }
            }
            if let error = catalog.loadError { Text(error) }
        }
        .searchable(text: $query, prompt: "Filter by name or identifier")
        .navigationTitle("Find Meter")
        .toolbar { Button("Close") { dismiss() } }
        .onAppear { if !session.scanning && requested == nil { session.scan() } }
        .onChange(of: session.phase) { phase in
            if phase == .ready, let requested, session.lastMeter?.id == requested { dismiss() }
        }
        .sheet(item: $adding) { draft in NavigationStack { ProfileEditor(catalog: catalog, draft: draft) } }
    }

    private func row(_ meter: NearbyMeter) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack { Text(meter.title); Spacer(); if let rssi = meter.rssi { Text("\(rssi) dBm").font(.caption) } }
            Text(meter.id.uuidString).font(.caption2).foregroundStyle(.secondary)
        }
    }
}
