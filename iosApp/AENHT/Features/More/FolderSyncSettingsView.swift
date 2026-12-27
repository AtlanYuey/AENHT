import SwiftUI

/// Settings › Sync Folder.
struct FolderSyncSettingsView: View {
    @State private var service = FolderSyncService.shared
    @State private var choosing = false

    var body: some View {
        @Bindable var service = service
        SettingsForm {
            Section {
                if service.isConfigured { LabeledContent("Folder", value: service.folderName) }
                Button(service.isConfigured ? "Change Folder" : "Choose Folder") { choosing = true }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Syncs the reading history and progress through a folder your devices share, for example in iCloud Drive or one kept by a sync app. Choose the same folder on each device.")
                    Text("Anyone who can open the folder can see the reading history in it.")
                    if !service.isConfigured, let error = service.error { Text(error).foregroundStyle(.red) }
                }
            }

            if service.isConfigured {
                Section("Sync Content") {
                    Toggle("Reading History and Progress", isOn: $service.history)
                    Toggle("Settings", isOn: $service.settings)
                }
                Section {
                    Toggle("Sync Automatically", isOn: $service.auto)
                    Button { service.syncNow() } label: {
                        HStack {
                            Text(service.syncing ? "Syncing…" : "Sync Now")
                            if service.syncing { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(service.syncing)
                    Button("Stop Using This Folder", role: .destructive) { service.stop() }
                } footer: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Automatically: while the app is open and when it goes to the background.")
                        if let error = service.error { Text(error).foregroundStyle(.red) }
                        if let date = service.lastSync {
                            Text("Last synced: \(date.formatted(date: .abbreviated, time: .shortened))")
                        }
                    }
                }
                if let devices = service.devices {
                    Section {
                        ForEach(Array(devices.enumerated()), id: \.offset) { _, device in
                            LabeledContent(device.name) {
                                Text(Date(timeIntervalSince1970: Double(device.updatedAt) / 1000).formatted(.relative(presentation: .named)))
                            }
                        }
                    } header: {
                        Text("Other Devices")
                    } footer: {
                        if devices.isEmpty { Text("None yet. Choose the same folder on another device; it can take a moment to show here.") }
                    }
                }
            }
        }
        .navigationTitle("Sync Folder")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder]) { result in
            if case .success(let folder) = result { service.choose(folder) }
        }
    }
}
