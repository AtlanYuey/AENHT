import CoreText
import Nuke
import Shared
import SwiftUI
import UIKit

/// A gallery card (`GalleryCard`) drawn by UIKit alone, for the lists that
/// scroll: the same look, in a small part of the time.
struct NativeGalleryCard: UIContentConfiguration {
    var item: GalleryItem
    var style: GalleryListStyle
    var fixed: GalleryCard.Fixed
    var showsSiteBadge = false
    /// From one line of the title to the next.
    var titleStep: CGFloat = 0
    /// Drawn over the cover (reading progress).
    var overlay: (() -> any UIContentConfiguration)?
    /// Another one for every time the card is configured: the same one again only changes [pressed].
    var version = 0
    var pressed = false

    func makeContentView() -> any UIView & UIContentView { NativeGalleryCardView(self) }

    func updated(for state: any UIConfigurationState) -> NativeGalleryCard {
        var new = self
        new.pressed = (state as? UICellConfigurationState)?.isHighlighted ?? false
        return new
    }
}

/// The cards' fonts and small pictures, made once for each text size and font.
@MainActor
private final class CardLook {
    private static var made: CardLook?

    static func of(_ traits: UITraitCollection) -> CardLook {
        let category = traits.preferredContentSizeCategory, family = AppFont.shared.family, dark = traits.userInterfaceStyle == .dark
        if let made, made.category == category, made.family == family, made.dark == dark { return made }
        let new = CardLook(category, family, dark, traits)
        made = new
        return new
    }

    private let category: UIContentSizeCategory
    private let family: String?
    private let dark: Bool
    let title: UIFont
    let overlayTitle: UIFont
    let chip: UIFont
    let badge: UIFont
    let rating: UIFont
    private let starColor: UIColor
    private var stars: [Int: UIImage] = [:]
    private var widths: [String: CGFloat] = [:]

    private init(_ category: UIContentSizeCategory, _ family: String?, _ dark: Bool, _ traits: UITraitCollection) {
        self.category = category
        self.family = family
        self.dark = dark
        let footnote = UIFont.preferredFont(forTextStyle: .footnote, compatibleWith: traits).pointSize
        let caption = UIFont.preferredFont(forTextStyle: .caption2, compatibleWith: traits).pointSize
        title = AppFont.shared.uiFont(size: footnote, weight: .medium)
        overlayTitle = AppFont.shared.uiFont(size: footnote, weight: .semibold)
        chip = AppFont.shared.uiFont(size: caption, weight: .medium)
        badge = AppFont.shared.uiFont(size: caption, weight: .bold)
        let digits = [[UIFontDescriptor.FeatureKey.type: kNumberSpacingType, .selector: kMonospacedNumbersSelector]]
        rating = UIFont(descriptor: AppFont.shared.uiFont(size: 11, weight: .semibold).fontDescriptor
            .addingAttributes([.featureSettings: digits]), size: 11)
        starColor = UIColor.systemOrange.resolvedColor(with: traits)
    }

    /// The width of a chip's text, up to a whole pixel.
    func width(_ text: String) -> CGFloat {
        if let known = widths[text] { return known }
        if widths.count >= 4096 { widths.removeAll(keepingCapacity: true) }
        let width = ceil((text as NSString).size(withAttributes: [.font: chip]).width * 2) / 2
        widths[text] = width
        return width
    }

    /// A star filled as far as [rating] goes (of 5).
    func star(_ rating: Double) -> UIImage? {
        let step = Int((min(max(rating / 5, 0), 1) * 50).rounded())
        if let known = stars[step] { return known }
        guard let symbol = UIImage(systemName: "star.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold)) else { return nil }
        let full = symbol.withTintColor(starColor, renderingMode: .alwaysOriginal)
        let image = UIGraphicsImageRenderer(size: full.size).image { context in
            full.draw(at: .zero, blendMode: .normal, alpha: 0.28)
            context.cgContext.clip(to: CGRect(x: 0, y: 0, width: full.size.width * CGFloat(step) / 50, height: full.size.height))
            full.draw(at: .zero)
        }
        stars[step] = image
        return image
    }
}

/// A line of text on a capsule.
private final class Pill: UIView {
    let label = UILabel()

    init() {
        super.init(frame: .zero)
        label.textAlignment = .center
        addSubview(label)
    }

    required init?(coder: NSCoder) { nil }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = min(bounds.width, bounds.height) / 2
        label.frame = bounds
    }
}

final class NativeGalleryCardView: UIView, UIContentView {
    private let cover = UIView()
    private let picture = UIImageView()
    private var failure: UIImageView?
    private var languagePill: Pill?
    private var dot: UIView?
    private var sitePill: Pill?
    private var overlay: (any UIView & UIContentView)?
    private var shade: CAGradientLayer?
    private let title = UILabel()
    /// The title's height at a width, once its lines are apart like the card's other version.
    private var titleSize: CGSize?
    private var chips: [Pill] = []
    private var names: [String] = []
    private var star: UIImageView?
    private var ratingLabel: UILabel?

    private var shown: NativeGalleryCard
    private var url: URL?
    private var failed = false
    private var loading: Task<Void, Never>?

    init(_ card: NativeGalleryCard) {
        shown = card
        shown.version = -1
        super.init(frame: .zero)
        cover.layer.cornerRadius = 12
        cover.layer.cornerCurve = .continuous
        cover.layer.borderWidth = 0.5
        cover.clipsToBounds = true
        picture.contentMode = .scaleAspectFill
        picture.clipsToBounds = true
        cover.addSubview(picture)
        addSubview(cover)
        addSubview(title)
        isAccessibilityElement = true
        accessibilityTraits = .button
        show(card)
    }

    required init?(coder: NSCoder) { nil }

    var configuration: any UIContentConfiguration {
        get { shown }
        set { if let card = newValue as? NativeGalleryCard { show(card) } }
    }

    func supports(_ configuration: any UIContentConfiguration) -> Bool { configuration is NativeGalleryCard }

    /// The size is the list's.
    override func systemLayoutSizeFitting(_ target: CGSize, withHorizontalFittingPriority horizontal: UILayoutPriority,
                                          verticalFittingPriority vertical: UILayoutPriority) -> CGSize { target }

    private func show(_ card: NativeGalleryCard) {
        let same = card.version == shown.version
        shown = card
        alpha = card.pressed ? 0.75 : 1
        if same { return }

        let item = card.item
        let look = CardLook.of(traitCollection)
        let store = TagStore.shared
        let overlaid = card.style == .compact
        let empty = UIColor.quaternaryLabel.resolvedColor(with: traitCollection)
        cover.backgroundColor = empty.withAlphaComponent(empty.cgColor.alpha * 0.6)
        cover.layer.borderColor = UIColor.label.resolvedColor(with: traitCollection).withAlphaComponent(0.08).cgColor
        load(item)

        // On the cover: the language in the category's color, or the category; the site.
        let category = item.categoryInfo(store)
        if let text = item.languageBadge {
            languagePill = pill(languagePill, text, look.badge, .white, category.map { $0.uiColor.withAlphaComponent(0.85) } ?? .black.withAlphaComponent(0.45), in: cover)
        }
        languagePill?.isHidden = item.languageBadge == nil
        if item.languageBadge == nil, let category = item.category {
            if dot == nil {
                let new = UIView()
                new.layer.cornerRadius = 5
                cover.addSubview(new)
                dot = new
            }
            dot?.backgroundColor = category.uiColor
        }
        dot?.isHidden = item.languageBadge != nil || item.category == nil
        if card.showsSiteBadge {
            sitePill = pill(sitePill, item.site.badge, look.badge, .white, .black.withAlphaComponent(0.45), in: cover)
        }
        sitePill?.isHidden = !card.showsSiteBadge

        titleSize = nil
        title.attributedText = nil
        title.text = item.prettyTitle
        title.font = overlaid ? look.overlayTitle : look.title
        title.textColor = overlaid ? .white : .label
        title.numberOfLines = card.fixed.titleLines
        title.lineBreakMode = .byTruncatingTail

        if overlaid, shade == nil {
            let new = CAGradientLayer()
            new.colors = [UIColor.clear.cgColor, UIColor.black.withAlphaComponent(0.55).cgColor, UIColor.black.withAlphaComponent(0.8).cgColor]
            cover.layer.insertSublayer(new, above: picture.layer)
            shade = new
        }
        shade?.isHidden = !overlaid
        // Over the cover's shade, or under the cover.
        let parent = overlaid ? cover : self
        if title.superview !== parent { parent.addSubview(title) }

        let footer = overlaid || card.fixed.footerHeight != nil
        names = footer && AppSettings.shared.showTags ? item.cardTagNames(store) : []
        for (index, name) in names.enumerated() {
            let view = pill(index < chips.count ? chips[index] : nil, name, look.chip, overlaid ? .white : .secondaryLabel,
                            overlaid ? .white.withAlphaComponent(0.2) : .tertiarySystemFill, in: parent)
            if index == chips.count { chips.append(view) }
        }
        for index in names.count..<max(names.count, chips.count) { chips[index].isHidden = true }

        let rating = footer ? item.rating ?? 0 : 0
        if rating > 0 {
            let label = ratingLabel ?? UILabel(), image = star ?? UIImageView()
            ratingLabel = label
            star = image
            if label.superview !== parent { parent.addSubview(label); parent.addSubview(image) }
            label.font = look.rating
            label.textColor = overlaid ? .white : .secondaryLabel
            label.text = String(format: "%.2f", rating)
            image.image = look.star(rating)
        }
        ratingLabel?.isHidden = rating <= 0
        star?.isHidden = rating <= 0

        if let content = card.overlay?() {
            if let overlay, overlay.supports(content) {
                overlay.configuration = content
            } else {
                overlay?.removeFromSuperview()
                let new = content.makeContentView()
                new.isUserInteractionEnabled = false
                new.backgroundColor = .clear
                cover.addSubview(new)
                overlay = new
            }
        } else {
            overlay?.removeFromSuperview()
            overlay = nil
        }

        accessibilityLabel = ([item.languageBadge, card.showsSiteBadge ? item.site.badge : nil, item.prettyTitle].compactMap { $0 }
            + names + (rating > 0 ? [String(format: "%.2f", rating)] : [])).joined(separator: ", ")
        setNeedsLayout()
    }

    private func pill(_ old: Pill?, _ text: String, _ font: UIFont, _ color: UIColor, _ background: UIColor, in parent: UIView) -> Pill {
        let view = old ?? Pill()
        if view.superview !== parent { parent.addSubview(view) }
        view.label.text = text
        view.label.font = font
        view.label.textColor = color
        view.backgroundColor = background
        view.isHidden = false
        return view
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = bounds.width
        guard width > 0 else { return }
        let item = shown.item
        let ratio: CGFloat = shown.style == .grid ? 0.75 : max(item.aspectRatio, 0.05)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        cover.frame = CGRect(x: 0, y: 0, width: width, height: width / ratio)
        picture.frame = cover.bounds
        overlay?.frame = cover.bounds
        failure?.center = CGPoint(x: cover.bounds.midX, y: cover.bounds.midY)
        dot?.frame = CGRect(x: 8, y: 8, width: 10, height: 10)
        if let languagePill, !languagePill.isHidden { languagePill.frame = CGRect(origin: CGPoint(x: 6, y: 6), size: badgeSize(languagePill)) }
        if let sitePill, !sitePill.isHidden {
            let size = badgeSize(sitePill)
            sitePill.frame = CGRect(origin: CGPoint(x: width - 6 - size.width, y: 6), size: size)
        }

        if shown.style == .compact {
            let inner = width - 20
            let text = titleHeight(inner)
            let line = names.isEmpty && (ratingLabel?.isHidden ?? true) ? 0 : footerHeight
            let top = cover.bounds.height - 10 - text
            title.frame = CGRect(x: 10, y: top, width: inner, height: text)
            if line > 0 { layoutFooter(CGRect(x: 10, y: top - 6 - line, width: inner, height: line)) }
            let shadeTop = top - (line > 0 ? 6 + line : 0) - 36
            shade?.frame = CGRect(x: 0, y: shadeTop, width: width, height: cover.bounds.height - shadeTop)
        } else {
            let top = cover.frame.maxY + 6
            let text = titleHeight(width)
            title.frame = CGRect(x: 0, y: top, width: width, height: min(text, max(text, shown.fixed.titleHeight)))
            if let line = shown.fixed.footerHeight {
                layoutFooter(CGRect(x: 0, y: top + shown.fixed.titleHeight + 6, width: width, height: line))
            }
        }
    }

    private func titleHeight(_ width: CGFloat) -> CGFloat {
        if let titleSize, titleSize.width == width { return titleSize.height }
        let color = title.textColor, font: UIFont = title.font, text = shown.item.prettyTitle
        title.attributedText = nil
        title.text = text
        title.font = font
        title.textColor = color
        var height = title.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let gap = shown.titleStep - font.lineHeight
        let lines = (height / font.lineHeight).rounded()
        if lines > 1, gap > 0.1 {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = gap
            style.lineBreakStrategy = .standard
            title.attributedText = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color as Any, .paragraphStyle: style])
            title.lineBreakMode = .byTruncatingTail
            height += gap * (lines - 1)
        }
        titleSize = CGSize(width: width, height: height)
        return height
    }

    private var footerHeight: CGFloat {
        let look = CardLook.of(traitCollection)
        return max(names.isEmpty ? 0 : ceil(look.chip.lineHeight) + 6, ratingLabel?.isHidden ?? true ? 0 : ceil(look.rating.lineHeight))
    }

    private func badgeSize(_ pill: Pill) -> CGSize {
        let size = pill.label.intrinsicContentSize
        return CGSize(width: size.width + 12, height: size.height + 6)
    }

    /// The tags that fit whole, and the rating on the right.
    private func layoutFooter(_ row: CGRect) {
        var right = row.maxX
        if let ratingLabel, let star, !ratingLabel.isHidden {
            let text = ratingLabel.intrinsicContentSize, image = star.image?.size ?? .zero
            ratingLabel.frame = CGRect(x: row.maxX - text.width, y: row.midY - text.height / 2, width: text.width, height: text.height)
            star.frame = CGRect(x: ratingLabel.frame.minX - 3 - image.width, y: row.midY - image.height / 2, width: image.width, height: image.height)
            right = star.frame.minX - 6
        }
        let look = CardLook.of(traitCollection)
        let height = ceil(look.chip.lineHeight) + 6
        var x = row.minX, full = false
        for (chip, name) in zip(chips, names) {
            let width = look.width(name) + 14
            full = full || x + width > right + 0.5
            chip.isHidden = full
            guard !full else { continue }
            chip.frame = CGRect(x: x, y: row.midY - height / 2, width: width, height: height)
            x += width + 5
        }
    }

    // MARK: The cover

    private func load(_ item: GalleryItem) {
        let next = item.thumbURL
        // The same picture, there or on its way.
        guard next != url || failed || next == nil else { return }
        loading?.cancel()
        loading = nil
        url = next
        fail(false)
        picture.layer.removeAllAnimations()
        picture.alpha = 1
        guard let next else {
            picture.image = nil
            return
        }
        if let ready = ImagePipeline.shared.cache[Self.request(next)]?.image {
            picture.image = ready
            return
        }
        picture.image = nil
        loading = Task { [weak self] in
            var image = try? await ImagePipeline.shared.image(for: Self.request(next))
            if image == nil, !Task.isCancelled, let saved = DownloadManager.shared.localURL(item: item, page: 0), saved != next {
                // Without the network, a downloaded gallery shows its first page.
                image = try? await ImagePipeline.shared.image(for: Self.request(saved))
            }
            guard let self, !Task.isCancelled, self.url == next else { return }
            guard let image else { return self.fail(true) }
            self.picture.image = image
            self.picture.alpha = 0
            UIView.animate(withDuration: 0.15, delay: 0, options: .allowUserInteraction) { self.picture.alpha = 1 }
        }
    }

    private func fail(_ value: Bool) {
        failed = value
        if value, failure == nil {
            let new = UIImageView(image: UIImage(systemName: "photo", withConfiguration: UIImage.SymbolConfiguration(textStyle: .title3)))
            new.tintColor = .tertiaryLabel
            cover.insertSubview(new, aboveSubview: picture)
            failure = new
            setNeedsLayout()
        }
        failure?.isHidden = !value
    }

    /// The same request as `CoverView`'s: one picture in memory for both.
    private static func request(_ url: URL) -> ImageRequest {
        ImageRequest(url: url, processors: [.resize(width: CoverView.cardWidth)])
    }

    /// The card without the empty corners of its cell, for the long press.
    var preview: UITargetedPreview {
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        parameters.visiblePath = UIBezierPath(roundedRect: bounds.insetBy(dx: -4, dy: -4), cornerRadius: 14)
        return UITargetedPreview(view: self, parameters: parameters)
    }
}

extension CategoryInfo {
    var uiColor: UIColor {
        UIColor(red: CGFloat((color >> 16) & 0xFF) / 255, green: CGFloat((color >> 8) & 0xFF) / 255, blue: CGFloat(color & 0xFF) / 255, alpha: 1)
    }

    @MainActor private static var named: [String: CategoryInfo] = [:]

    /// nhentai's category tag as E-Hentai's category.
    @MainActor static func of(_ label: String) -> CategoryInfo? {
        if let known = named[label] { return known }
        guard let category = EhCategory.companion.fromLabel(label: label) else { return nil }
        let info = CategoryInfo(category)
        named[label] = info
        return info
    }
}

@MainActor
extension GalleryItem {
    /// The category on both sites (nhentai's is a tag).
    func categoryInfo(_ store: TagStore) -> CategoryInfo? {
        if let category { return category }
        guard site == .nhentai else { return nil }
        for id in tagIDs {
            if let tag = store.tag(id), tag.type == "category", let category = CategoryInfo.of(tag.name) { return category }
        }
        return nil
    }

    /// The names on the card's tag chips (translated when the setting is on).
    func cardTagNames(_ store: TagStore) -> [String] {
        if site == .nhentai { return store.cardTags(for: tagIDs).map { store.displayName($0.name, type: $0.type) } }
        return ehTags.prefix(8).map { store.displayName($0, type: store.ehNamespaces($0).first ?? "tag") }
    }
}
