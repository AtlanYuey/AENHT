import SwiftUI

/// Settings › Sync Folder.
struct FolderSyncSettingsView: View {
    @State private var service = FolderSyncService.shared
    @State private var choosing = false
    @State private var password = ""
    @State private var cancelled = false
    @State private var confirmStop = false

    /// Whether this copy may be signed so that iOS gives it no folder.
    private var needsSigning: Bool {
        AppSignature.current == .other || (cancelled && AppSignature.current != .same)
    }

    var body: some View {
        @Bindable var service = service
        SettingsForm {
            Section {
                if service.isConfigured { LabeledContent("Folder", value: service.folderName) }
                Button(service.isConfigured ? "Change Folder" : "Choose Folder") { choosing = true }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Syncs the reading history and progress through a folder your devices share, for example in iCloud Drive or one kept by a sync app. Choose the same folder on each device.")
                    if !service.isConfigured, let error = service.error { Text(error).foregroundStyle(.red) }
                    if !service.isConfigured, needsSigning {
                        Text("If nothing happens when you tap Open, sign the app again with the certificate's bundle ID, or use WebDAV Sync instead.")
                            .foregroundStyle(.orange)
                    }
                }
            }

            if service.isConfigured {
                Section {
                    Toggle("Reading History, Progress, Favorite Artists and Tags", isOn: $service.history)
                    Toggle("Settings", isOn: $service.settings)
                    if service.hasPassword { Toggle("Accounts", isOn: $service.accounts) }
                } header: {
                    Text("Sync Content")
                } footer: {
                    Text("Accounts are synced only when the folder has a password: E-Hentai logins and nhentai API keys. Other nhentai logins aren't. Logging out only affects this device.")
                }
                Section {
                    SecureField("Password", text: $password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                    Button(service.hasPassword ? "Change Password" : "Set Password") {
                        service.changePassword(password)
                        password = ""
                    }
                    .disabled(password.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if service.hasPassword {
                        Button("Remove Password", role: .destructive) { service.changePassword("") }
                    }
                } header: {
                    Text("Password")
                } footer: {
                    Text("The files in the folder are always encrypted. Without a password, anyone with AENHT can still open them; with one, only devices with the same password can.")
                }
                Section {
                    Toggle("Sync Automatically", isOn: $service.auto)
                    if service.auto { Toggle("Show Sync Status When Opening", isOn: $service.showsNotice) }
                    Button { service.syncNow() } label: {
                        HStack {
                            Text(service.syncing ? "Syncing…" : "Sync Now")
                            if service.syncing { Spacer(); ProgressView() }
                        }
                    }
                    .disabled(service.syncing)
                    Button("Stop Using This Folder", role: .destructive) { confirmStop = true }
                        .confirmationDialog("Stop using this folder? The files in it stay.", isPresented: $confirmStop, titleVisibility: .visible) {
                            Button("Stop Using This Folder", role: .destructive) { service.stop() }
                        }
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
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.folder], allowsMultipleSelection: false) { result in
            switch result {
            case .success(let folders): if let folder = folders.first { service.choose(folder) }
            case .failure(let error): if (error as? CocoaError)?.code != .userCancelled { service.choiceFailed() }
            }
        } onCancellation: {
            cancelled = true
        }
    }
}
