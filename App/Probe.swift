import CoreText
import SwiftUI
import UIKit

struct Page: View {
    @State private var extra = false
    var body: some View {
        NavigationStack {
            Form {
                Section("Header key Abg") {
                    Text("Row default Abg")
                    Picker("Picker Abg", selection: .constant(1)) { Text("One Abg").tag(1) }
                    Button("Button Abg") {}
                }
                Section { Text("Only a footer") } footer: { Text("Footer default Abg, long enough to go over the end of the line and on to the next one.") }
                Section { Text("Empty conditional footer") } header: { Text("Header view Abg") } footer: { if extra { Text("Not shown") } }
                Section { Text("No header at all") }
                Section(String("Header string Abg")) {
                    Text("headline Abg").font(.headline)
                    Text("medium Abg").font(.footnote.weight(.medium))
                }
            }
            .navigationTitle("Title Abg").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done Abg") {} }
        }
    }
}
@main struct ProbeApp: App {
    init() {
        for u in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [] { print(AppFont.register(u) ?? "?") }
    }
    var body: some Scene { WindowGroup {
        TabView {
            Tab("Home Abg", systemImage: "house") { Page() }
            Tab("Favorites Abg", systemImage: "heart") { Page() }
        }
        .modifier(AppFontText())
        .task {
            // Chosen while the app is open.
            let family = ProcessInfo.processInfo.environment["FAMILY"] ?? ""
            try? await Task.sleep(for: .seconds(2))
            if !family.isEmpty { AppFont.shared.family = family }
            if ProcessInfo.processInfo.environment["BACK"] != nil {
                try? await Task.sleep(for: .seconds(1)); AppFont.shared.family = nil
            }
        }
    } }
}
