import Shared
import SwiftUI
import UniformTypeIdentifiers

/// Settings › Appearance › Font.
struct FontSettingsView: View {
    @State private var fonts = FontLibrary.shared
    @State private var region = AyFont.companion.find(id: String(FontLibrary.shared.selected.dropFirst(3)))?.region
        ?? AyFont.companion.regionFor(language: Locale.preferredLanguages.first ?? "en")
    @State private var importing = false
    @State private var message: String?

    private static let downloadFailed = String(localized: "The font couldn't be downloaded. Check the network and try again.")
    private static let unusable = String(localized: "This file isn't a font that can be used.")

    var body: some View {
        SettingsForm {
            Section {
                choice(String(localized: "System Font"), chosen: fonts.selected.isEmpty) { fonts.select("") }
            }
            Section {
                Picker("Region", selection: $region) {
                    Text("Simplified Chinese").tag("SC")
                    Text("Traditional Chinese (Taiwan)").tag("TC")
                    Text("Traditional Chinese (Hong Kong)").tag("HK")
                    Text("Japanese").tag("JP")
                    Text("Korean").tag("KR")
                }
                ForEach(FontLibrary.ayFonts.filter { $0.region == region }, id: \.id) { font in
                    choice(font.name, chosen: fonts.selected == "ay:\(font.id)", detail: detail(font)) {
                        if fonts.downloading == font.id {
                            fonts.cancelDownload()
                        } else {
                            fonts.use(font) { message = Self.downloadFailed }
                        }
                    }
                }
                if !fonts.downloaded.isEmpty {
                    Button("Delete Downloaded Fonts", role: .destructive) { fonts.deleteDownloaded() }
                }
            } header: {
                Text(verbatim: "AY-Fonts")
            } footer: {
                Text("A Chinese, Japanese and Korean font in two styles, square and rounded (R). It is downloaded from GitHub the first time you choose it.")
            }
            Section {
                ForEach(fonts.imported) { font in
                    choice(font.family, chosen: fonts.selected == font.id) {
                        if !fonts.select(font.id) { message = Self.unusable }
                    }
                    .swipeActions { Button("Delete", role: .destructive) { fonts.delete(font) } }
                    .contextMenu { Button("Delete", systemImage: "trash", role: .destructive) { fonts.delete(font) } }
                }
                Button("Import Font Files") { importing = true }
            } header: {
                Text("Imported Fonts")
            } footer: {
                Text("TTF, OTF or TTC files. Choose all the weights of a font together; a variable font has them in one file.")
            }
        }
        .navigationTitle("Font")
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $importing, allowedContentTypes: [.font], allowsMultipleSelection: true) { result in
            if case .success(let files) = result, !files.isEmpty, !fonts.add(files) { message = Self.unusable }
        }
        .alert("Font", isPresented: Binding { message != nil } set: { if !$0 { message = nil } }) {
            Button("OK") {}
        } message: {
            Text(message ?? "")
        }
    }

    private func detail(_ font: AyFont) -> String? {
        if fonts.downloading == font.id { return "\(Int(fonts.progress * 100))%" }
        return fonts.downloaded.contains(font.id) ? nil : "\(font.megabytes) MB"
    }

    private func choice(_ name: String, chosen: Bool, detail: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(verbatim: name).foregroundStyle(Color.primary)
                Spacer()
                if let detail { Text(verbatim: detail).foregroundStyle(.secondary).monospacedDigit() }
                if chosen { Image(systemName: "checkmark").fontWeight(.semibold) }
            }
            .contentShape(Rectangle())
        }
        .accessibilityAddTraits(chosen ? .isSelected : [])
    }
}
