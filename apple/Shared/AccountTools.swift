import SwiftUI
import TwogetherKit
import UniformTypeIdentifiers

private struct ExportFile: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    let data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else { throw ServiceError.invalid }
        self.data = try PersonalExport.checked(data)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct AccountTools: View {
    @Bindable var store: LetterStore
    @State private var confirmExport = false
    @State private var exporting = false
    @State private var export: ExportFile?
    @State private var deleting = false

    var body: some View {
        Button("Export my notes…", systemImage: "arrow.down.doc") { confirmExport = true }
            .buttonStyle(.borderless).frame(minHeight: 44)
            .confirmationDialog("Save an unencrypted copy?", isPresented: $confirmExport, titleVisibility: .visible) {
                Button("Choose where to save") {
                    Task {
                        if let bytes = await store.personalExport() {
                            export = ExportFile(data: bytes)
                            exporting = true
                        }
                    }
                }
            } message: {
                Text("The file includes your first name, time zone, dates, questions and your text from the current pairing. It marks voice notes without including recordings. Choose a private location.")
            }
            .fileExporter(isPresented: $exporting, document: export, contentTypes: [.json],
                          defaultFilename: "Twogether") { result in
                export = nil
                switch result {
                case .success: store.message = "Your export has been saved."
                case .failure: store.message = "Couldn’t save the file. Check the location and try again."
                }
            } onCancellation: { export = nil }
            .disabled(store.busy)
        Button("Delete my account…", role: .destructive) { deleting = true }
            .frame(minHeight: 44)
            .confirmationDialog("Permanently delete this account?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete account and history", role: .destructive) { Task { await store.deleteAccount() } }
            } message: {
                Text("Your account and shared history will be deleted for both people. Saved exports remain outside Twogether. This cannot be undone.")
            }
    }
}

struct ProfileEditor: View {
    @Bindable var store: LetterStore
    @State private var zonePicker = false
    @State private var editing = false
    @State private var input = ""
    @State private var search = ""
    private var zones: [String] {
        (["UTC"] + TimeZone.knownTimeZoneIdentifiers.filter { $0.contains("/") })
            .filter { search.isEmpty || $0.replacingOccurrences(of: "_", with: " ").localizedCaseInsensitiveContains(search) }
    }

    var body: some View {
        if let profile = store.snapshot?.me {
            if editing {
                TextField("First name", text: $input).entryField()
                Primary("Save name", busy: store.busy) {
                    Task {
                        if await store.perform(.profile, ["name": input.trimmingCharacters(in: .whitespacesAndNewlines)]) {
                            editing = false
                        }
                    }
                }.disabled(input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                QuietButton("Cancel") { editing = false }
            } else {
                Button("Edit my name") { input = profile.name; editing = true }.frame(minHeight: 44)
            }
            Button {
                search = ""
                zonePicker = true
            } label: {
                Label("Time zone · " + profile.zone.replacingOccurrences(of: "_", with: " "), systemImage: "globe")
                    .multilineTextAlignment(.leading).frame(minHeight: 44)
            }
            .buttonStyle(.borderless)
            .sheet(isPresented: $zonePicker) {
                NavigationStack {
                    List(zones, id: \.self) { zone in
                        Button {
                            zonePicker = false
                            Task { await store.perform(.profile, ["name": profile.name, "zone": zone]) }
                        } label: {
                            HStack {
                                Text(zone.replacingOccurrences(of: "_", with: " "))
                                Spacer()
                                if profile.zone == zone { Image(systemName: "checkmark") }
                            }
                            .frame(minHeight: 44).contentShape(Rectangle())
                        }
                        .accessibilityAddTraits(profile.zone == zone ? .isSelected : [])
                    }
                    .searchable(text: $search, prompt: "City or region")
                    .navigationTitle("Your time zone").compactTitle()
                    .toolbar { Button("Cancel") { zonePicker = false } }
                }.frame(minWidth: 300, idealWidth: 420, minHeight: 400, idealHeight: 550)
            }
            Text("Applies to future invitations you create. Your current shared day stays the same.")
                .font(.subheadline).foregroundStyle(Paper.muted)
            VStack(alignment: .leading, spacing: 8) {
                Text("Question language").font(.headline)
                Picker("Question language", selection: Binding(get: { profile.language ?? "en" }, set: { language in
                    Task { await store.perform(.language, ["language": language]) }
                })) {
                    Text("English").tag("en")
                    Text("Español").tag("es")
                }.labelsHidden().pickerStyle(.segmented).disabled(store.busy)
                Text("Only your questions change. Both notes stay in the words you wrote.")
                    .font(.subheadline).foregroundStyle(Paper.muted)
            }
        }
    }
}
