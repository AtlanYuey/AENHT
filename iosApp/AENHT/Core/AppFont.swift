import CoreText
import Observation
import SwiftUI
import UIKit

/// The family the app's text is drawn in (Settings › Appearance › Font); nil
/// for Apple's font. The text styles below read it, so text on screen
/// changes at once.
@Observable
final class AppFont: @unchecked Sendable {
    static let shared = AppFont()
    var family: String?

    /// Makes the fonts in [file] usable in the app; their family, nil when it isn't a font.
    static func register(_ file: URL) -> String? {
        guard let family = family(of: file) else { return nil }
        // Registered already is fine too.
        CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil)
        return UIFont.fontNames(forFamilyName: family).isEmpty ? nil : family
    }

    static func unregister(_ file: URL) { CTFontManagerUnregisterFontsForURL(file as CFURL, .process, nil) }

    static func family(of file: URL) -> String? {
        let fonts = CTFontManagerCreateFontDescriptorsFromURL(file as CFURL) as? [CTFontDescriptor]
        return fonts?.first.flatMap { CTFontDescriptorCopyAttribute($0, kCTFontFamilyNameAttribute) as? String }
    }

    /// The chosen font for UIKit (the size as given: scaled by the caller).
    func uiFont(size: CGFloat, weight: UIFont.Weight) -> UIFont {
        guard let family else { return .systemFont(ofSize: size, weight: weight) }
        let descriptor = UIFontDescriptor(fontAttributes: [.family: family, .traits: [UIFontDescriptor.TraitKey.weight: weight]])
        return UIFont(descriptor: descriptor, size: size)
    }

    /// The chosen font at a size of its own.
    func fixed(_ size: CGFloat, _ weight: Font.Weight) -> Font {
        guard let family else { return .system(size: size, weight: weight) }
        return Font.custom(family, fixedSize: size).weight(weight)
    }

    fileprivate func style(_ style: Font.TextStyle, _ size: CGFloat, _ weight: Font.Weight? = nil) -> Font {
        guard let family else { return .system(style) }
        let font = Font.custom(family, size: size, relativeTo: style)
        return weight.map { font.weight($0) } ?? font
    }
}

/// The text styles in the chosen font. In this app these are the ones
/// `.font(.body)` and the like mean; the sizes are Apple's.
extension Font {
    static var largeTitle: Font { AppFont.shared.style(.largeTitle, 34) }
    static var title: Font { AppFont.shared.style(.title, 28) }
    static var title2: Font { AppFont.shared.style(.title2, 22) }
    static var title3: Font { AppFont.shared.style(.title3, 20) }
    static var headline: Font { AppFont.shared.style(.headline, 17, .semibold) }
    static var body: Font { AppFont.shared.style(.body, 17) }
    static var callout: Font { AppFont.shared.style(.callout, 16) }
    static var subheadline: Font { AppFont.shared.style(.subheadline, 15) }
    static var footnote: Font { AppFont.shared.style(.footnote, 13) }
    static var caption: Font { AppFont.shared.style(.caption, 12) }
    static var caption2: Font { AppFont.shared.style(.caption2, 11) }
}

/// A section whose header and footer are in the chosen font at Apple's sizes
/// for them (the font for all text, below, would draw them like rows). In
/// this app `Section` means this one.
struct Section<Parent: View, Content: View, Footer: View>: View {
    private let section: SwiftUI.Section<Parent, Content, Footer>
    var body: some View { section }
}

typealias SectionText<V: View> = ModifiedContent<V, _EnvironmentKeyTransformModifier<Font?>>

private func sectionText<V: View>(_ text: V, _ style: Font) -> SectionText<V> {
    let font = AppFont.shared.family == nil ? nil : style
    return text.modifier(_EnvironmentKeyTransformModifier(keyPath: \.font) { if let font { $0 = font } })
}

private var sectionHeader: Font {
    if #available(iOS 26, *) { .headline } else { .footnote }
}

extension Section where Parent == EmptyView, Footer == EmptyView {
    init(@ViewBuilder content: () -> Content) { section = SwiftUI.Section(content: content) }
}

extension Section where Footer == EmptyView {
    init(_ title: LocalizedStringKey, @ViewBuilder content: () -> Content) where Parent == SectionText<Text> {
        section = SwiftUI.Section(content: content, header: { sectionText(Text(title), sectionHeader) })
    }

    @_disfavoredOverload
    init<S: StringProtocol>(_ title: S, @ViewBuilder content: () -> Content) where Parent == SectionText<Text> {
        section = SwiftUI.Section(content: content, header: { sectionText(Text(title), sectionHeader) })
    }

    init<V: View>(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> V) where Parent == SectionText<V> {
        section = SwiftUI.Section(content: content, header: { sectionText(header(), sectionHeader) })
    }
}

extension Section where Parent == EmptyView {
    init<V: View>(@ViewBuilder content: () -> Content, @ViewBuilder footer: () -> V) where Footer == SectionText<V> {
        section = SwiftUI.Section(content: content, footer: { sectionText(footer(), .footnote) })
    }
}

extension Section {
    init<V: View, W: View>(@ViewBuilder content: () -> Content, @ViewBuilder header: () -> V, @ViewBuilder footer: () -> W)
    where Parent == SectionText<V>, Footer == SectionText<W> {
        section = SwiftUI.Section(content: content, header: { sectionText(header(), sectionHeader) },
                                  footer: { sectionText(footer(), .footnote) })
    }
}

/// Text without a style of its own (rows, buttons) in the chosen font, and
/// the bars' titles, which UIKit draws.
struct AppFontText: ViewModifier {
    func body(content: Content) -> some View {
        let family = AppFont.shared.family
        content
            .environment(\.font, family == nil ? nil : .body)
            .onChange(of: family, initial: true) { Self.updateBars() }
    }

    @MainActor private static var changed = false

    @MainActor static func updateBars() {
        let font = AppFont.shared
        // The bars stay as the system draws them until a font has been chosen.
        guard font.family != nil || changed else { return }
        changed = true
        func attributes(_ size: CGFloat, _ weight: UIFont.Weight) -> [NSAttributedString.Key: Any]? {
            font.family == nil ? nil : [.font: font.uiFont(size: size, weight: weight)]
        }
        func set(_ bar: UINavigationBar) {
            bar.titleTextAttributes = attributes(17, .semibold)
            bar.largeTitleTextAttributes = attributes(34, .bold)
        }
        func set(_ item: UITabBarItem) {
            for state in [UIControl.State.normal, .selected] { item.setTitleTextAttributes(attributes(10, .medium), for: state) }
        }
        set(UINavigationBar.appearance())
        set(UITabBarItem.appearance())
        func walk(_ view: UIView) {
            if let bar = view as? UINavigationBar { set(bar); bar.setNeedsLayout() }
            if let bar = view as? UITabBar { bar.items?.forEach(set); bar.setNeedsLayout() }
            view.subviews.forEach(walk)
        }
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).forEach(walk)
    }
}
