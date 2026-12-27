import CoreText
import SwiftUI
import UIKit

@Observable final class Fonts {
    static let shared = Fonts()
    var family: String?
    static func size(_ s: UIFont.TextStyle) -> CGFloat { UIFont.preferredFont(forTextStyle: s, compatibleWith: UITraitCollection(preferredContentSizeCategory: .large)).pointSize }
}
extension Font {
    static func app(_ s: Font.TextStyle, _ u: UIFont.TextStyle, _ w: Font.Weight? = nil) -> Font {
        guard let f = Fonts.shared.family else { return .system(s) }
        let c = Font.custom(f, size: Fonts.size(u), relativeTo: s)
        return w.map { c.weight($0) } ?? c
    }
    static var body: Font { app(.body, .body) }
    static var headline: Font { app(.headline, .headline, .semibold) }
    static var subheadline: Font { app(.subheadline, .subheadline) }
    static var footnote: Font { app(.footnote, .footnote) }
    static var caption: Font { app(.caption, .caption1) }
    static var title2: Font { app(.title2, .title2) }
}
struct Page: View {
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Row default Abg")
                    Toggle("Toggle Abg", isOn: .constant(true))
                    LabeledContent("Label Abg", value: "Value Abg")
                    Picker("Picker Abg", selection: .constant(1)) { Text("One Abg").tag(1) }
                    Button("Button Abg") {}
                    TextField("Field Abg", text: .constant(""))
                } header: { Text("Header default Abg") } footer: { Text("Footer default Abg") }
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("body regular Abg").font(.body)
                        Text("body medium Abg").font(.body.weight(.medium))
                        Text("body semibold Abg").font(.body.weight(.semibold))
                        Text("body bold() Abg").font(.body.bold())
                        Text("fontWeight heavy Abg").font(.body).fontWeight(.heavy)
                        Text("headline Abg").font(.headline)
                        Text("headline.weight(.bold) Abg").font(.headline.weight(.bold))
                        Text("title2.bold Abg").font(.title2.bold())
                        Text("sub semibold Abg").font(.subheadline.weight(.semibold))
                        Text("0123 mono digit").font(.footnote.monospacedDigit())
                        Text("mono Abg").font(.footnote.monospaced())
                        Label("Label Abg", systemImage: "star.fill").font(.caption.weight(.bold))
                    }
                } header: { Text("Header set Abg").font(.footnote) } footer: { VStack { Text("Footer in VStack Abg") } }
            }
            .navigationTitle("Title Abg").navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("Done Abg") {} }
        }
        .environment(\.font, Fonts.shared.family == nil ? nil : .body)
    }
}
@main struct ProbeApp: App {
    init() {
        for u in Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil) ?? [] { CTFontManagerRegisterFontsForURL(u as CFURL, .process, nil) }
        let f = ProcessInfo.processInfo.environment["FAMILY"] ?? ""
        print("families", UIFont.familyNames.filter { $0.hasPrefix("Play") || $0.hasPrefix("Lob") || $0.hasPrefix("Atl") })
        Fonts.shared.family = f.isEmpty ? nil : f
    }
    var body: some Scene { WindowGroup { Page().onAppear {
        // Live change, the way the app will do it: bars that exist already.
        guard let f = Fonts.shared.family else { return }
        let d = UIFontDescriptor(fontAttributes: [.family: f, .traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.semibold]])
        let a: [NSAttributedString.Key: Any] = [.font: UIFont(descriptor: d, size: 17)]
        UINavigationBar.appearance().titleTextAttributes = a
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            func walk(_ v: UIView) { if let b = v as? UINavigationBar { b.titleTextAttributes = a }; v.subviews.forEach(walk) }
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).forEach(walk)
        }
    } } }
}
