import SwiftUI

struct ProfilesView: View {
    @ObservedObject var catalog: ProfileCatalog
    @State private var selection: String?
    @State private var editing: MeterProfile?
    @State private var deleting: MeterProfile?
    @State private var error: String?

    private var selected: MeterProfile? { catalog.profiles.first { $0.id == selection } }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Table(catalog.profiles, selection: $selection) {
                TableColumn("Meter", value: \.name)
                TableColumn("Advertised name or identifier", value: \.match)
                TableColumn("Measurement format") { Text($0.decoder.title) }
                TableColumn("Source") { Text(catalog.isBuiltIn($0.id) ? "Built-in" : "Custom") }.width(65)
            }
            if let row = selected {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                    GridRow { Text("Service"); Text(row.service) }
                    GridRow { Text("Characteristic"); Text(row.characteristic) }
                    if !row.startCommand.isEmpty { GridRow { Text("Start command"); Text(row.startCommand) } }
                }.font(.callout).textSelection(.enabled)
            }
            if let message = error ?? catalog.loadError { Text(message).foregroundStyle(.red) }
            HStack {
                Button("Add Profile…") { editing = MeterProfile() }
                Button("Duplicate…") {
                    if var row = selected {
                        row.id = UUID().uuidString
                        row.name += " copy"
                        row.match = ""
                        editing = row
                    }
                }.disabled(selected == nil)
                Spacer()
                Button("Edit…") { editing = selected }
                    .disabled(selected.map { catalog.isBuiltIn($0.id) } ?? true)
                Button("Delete…", role: .destructive) { deleting = selected }
                    .disabled(selected.map { catalog.isBuiltIn($0.id) } ?? true)
            }
            .disabled(catalog.loadError != nil)
        }
        .padding()
        .frame(minWidth: 700, minHeight: 340)
        .sheet(item: $editing) { row in
            ProfileEditor(catalog: catalog, draft: row) { saved in selection = saved.id }
        }
        .confirmationDialog("Delete this custom profile?", isPresented: Binding(
            get: { deleting != nil }, set: { if !$0 { deleting = nil } }
        ), presenting: deleting) { row in
            Button("Delete \(row.name)", role: .destructive) {
                do { try catalog.remove(row.id); selection = nil } catch { self.error = error.localizedDescription }
            }
        }
    }
}

struct ProfileEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var catalog: ProfileCatalog
    @State var draft: MeterProfile
    var onSave: (MeterProfile) -> Void
    @State private var template = ""
    @State private var error: String?

    private var isNew: Bool { !catalog.profiles.contains { $0.id == draft.id } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(isNew ? "Add Device Profile" : "Edit Device Profile").font(.title2.bold())
            Form {
                TextField("Display name", text: $draft.name)
                TextField("Advertised name or identifier", text: $draft.match)
                Picker("Copy protocol from", selection: $template) {
                    Text("Choose a profile…").tag("")
                    ForEach(catalog.profiles) { Text($0.name).tag($0.id) }
                }.onChange(of: template) { id in
                    guard let row = catalog.profiles.first(where: { $0.id == id }) else { return }
                    draft.service = row.service
                    draft.characteristic = row.characteristic
                    draft.decoder = row.decoder
                    draft.startCommand = row.startCommand
                }
                TextField("Service UUID", text: $draft.service)
                TextField("Notification characteristic UUID", text: $draft.characteristic)
                Picker("Measurement format", selection: $draft.decoder) {
                    ForEach(MeasurementDecoder.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                TextField("Start command (optional hex)", text: $draft.startCommand)
            }
            Text("Use the meter’s BLE protocol details. A start command is written to the notification characteristic after subscribing.")
                .font(.callout).foregroundStyle(.secondary)
            if let error { Text(error).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save Profile") {
                    do { try catalog.save(draft); onSave(draft); dismiss() }
                    catch { self.error = error.localizedDescription }
                }.keyboardShortcut(.defaultAction)
            }
        }.padding(20).frame(width: 560)
    }
}
