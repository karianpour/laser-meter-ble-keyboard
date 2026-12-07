import SwiftUI

struct ProfilesScreen: View {
    @ObservedObject var catalog: ProfileCatalog
    @State private var editing: MeterProfile?
    @State private var error: String?

    var body: some View {
        List {
            ForEach(catalog.profiles) { row in
                NavigationLink {
                    List {
                        LabeledContent("Matches", value: row.match)
                        LabeledContent("Format", value: row.decoder.title)
                        Section("Service") { Text(row.service).textSelection(.enabled) }
                        Section("Characteristic") { Text(row.characteristic).textSelection(.enabled) }
                        if !row.startCommand.isEmpty { Section("Start command") { Text(row.startCommand) } }
                        Button("Duplicate…") {
                            var copy = row
                            copy.id = UUID().uuidString
                            copy.match = ""
                            editing = copy
                        }
                        if !catalog.isBuiltIn(row.id) { Button("Edit…") { editing = row } }
                    }.navigationTitle(row.name)
                } label: {
                    VStack(alignment: .leading) { Text(row.name); Text(row.match).font(.caption).foregroundStyle(.secondary) }
                }
                .swipeActions {
                    if !catalog.isBuiltIn(row.id) {
                        Button("Delete", role: .destructive) {
                            do { try catalog.remove(row.id) } catch { self.error = error.localizedDescription }
                        }
                    }
                }
            }
            if let message = error ?? catalog.loadError { Text(message) }
        }
        .navigationTitle("Device Profiles")
        .toolbar { Button { editing = MeterProfile() } label: { Label("Add Profile", systemImage: "plus") } }
        .sheet(item: $editing) { draft in NavigationStack { ProfileEditor(catalog: catalog, draft: draft) } }
    }
}

struct ProfileEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var catalog: ProfileCatalog
    @State var draft: MeterProfile
    @State private var error: String?

    var body: some View {
        Form {
            Section("Meter") {
                TextField("Display name", text: $draft.name)
                TextField("Advertised name or identifier", text: $draft.match)
            }
            Section("Bluetooth protocol") {
                Menu("Copy protocol from…") {
                    ForEach(catalog.profiles) { row in
                        Button(row.name) {
                            draft.service = row.service
                            draft.characteristic = row.characteristic
                            draft.startCommand = row.startCommand
                            draft.decoder = row.decoder
                        }
                    }
                }
                TextField("Service UUID", text: $draft.service)
                TextField("Characteristic UUID", text: $draft.characteristic)
                Picker("Format", selection: $draft.decoder) { ForEach(MeasurementDecoder.allCases, id: \.self) { Text($0.title).tag($0) } }
                TextField("Optional start command (hex)", text: $draft.startCommand)
            }
            if let error { Text(error).foregroundStyle(.red) }
        }
        .textInputAutocapitalization(.never).autocorrectionDisabled()
        .navigationTitle("Meter Profile").navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") {
                    do { try catalog.save(draft); dismiss() } catch { self.error = error.localizedDescription }
                }
            }
        }
    }
}
