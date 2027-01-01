import CoreText
import Nuke
import Shared
import SwiftUI
import UIKit

/// The sizes of the lines of a row (`GalleryRow`), as SwiftUI draws them.
struct GalleryRowSizes {
    /// The title at one, two and three lines.
    var titles: [CGFloat]
    var pages: CGFloat
    var uploader: CGFloat
    /// From the start of the pages' line to its text, after the icon.
    var pagesInset: CGFloat
    var category: CGFloat
    var stars: CGSize
}

/// A gallery card (`GalleryCard`, or `GalleryRow` in the list style) drawn by UIKit alone, for the lists that
/// scroll: the same look, in a small part of the time.
struct NativeGalleryCard: UIContentConfiguration {
    var item: GalleryItem
    var style: GalleryListStyle
    var fixed: GalleryCard.Fixed
    var showsSiteBadge = false
    /// From one line of the title to the next.
    var titleStep: CGFloat = 0
    /// In the list style.
    var row: GalleryRowSizes?
    /// Drawn over the cover (reading progress).
    var overlay: (() -> any UIContentConfiguration)?
    /// The note kept with a favorite, under the title (`CardNote`).
    var note: (() -> any UIContentConfiguration)?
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
    let rowTitle: UIFont
    let rowLine: UIFont
    let rowCategory: UIFont
    let pagesIcon: UIImage?
    private var starRows: [String: UIImage] = [:]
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
        let subheadline = UIFont.preferredFont(forTextStyle: .subheadline, compatibleWith: traits).pointSize
        rowTitle = AppFont.shared.uiFont(size: subheadline, weight: .semibold)
        rowLine = AppFont.shared.uiFont(size: footnote, weight: .regular)
        rowCategory = AppFont.shared.uiFont(size: caption, weight: .semibold)
        pagesIcon = UIImage(systemName: "doc.on.doc", withConfiguration: UIImage.SymbolConfiguration(pointSize: footnote, weight: .regular))
    }

    /// Five stars, in half steps (`RatingStars`).
    func starRow(_ rating: Double, size: CGSize) -> UIImage {
        let names = (0..<5).map { index in
            let fill = min(max(rating - Double(index), 0), 1)
            return fill >= 0.75 ? "star.fill" : fill >= 0.25 ? "star.leadinghalf.filled" : "star"
        }
        let key = names.joined()
        if let known = starRows[key] { return known }
        let configuration = UIImage.SymbolConfiguration(pointSize: 12, weight: .regular)
        let step = (size.width + 1) / 5
        let image = UIGraphicsImageRenderer(size: size).image { _ in
            for (index, name) in names.enumerated() {
                guard let star = UIImage(systemName: name, withConfiguration: configuration)?
                    .withTintColor(starColor, renderingMode: .alwaysOriginal) else { continue }
                star.draw(at: CGPoint(x: CGFloat(index) * step + (step - 1 - star.size.width) / 2, y: (size.height - star.size.height) / 2))
            }
        }
        starRows[key] = image
        return image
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
    private var titleLines = 1
    private var chips: [Pill] = []
    private var names: [String] = []
    private var star: UIImageView?
    private var ratingLabel: UILabel?
    /// The list style's other lines.
    private var pagesIcon: UIImageView?
    private var pagesLabel: UILabel?
    private var categoryPill: Pill?
    private var stars: UIImageView?
    private var uploaderLabel: UILabel?
    private var divider: UIView?
    private var note: (any UIView & UIContentView)?
    /// The note's height at a width.
    private var noteSize: CGSize?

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

    /// The size is the list's, but a row's height is its own.
    override func systemLayoutSizeFitting(_ target: CGSize, withHorizontalFittingPriority horizontal: UILayoutPriority,
                                          verticalFittingPriority vertical: UILayoutPriority) -> CGSize {
        guard shown.style == .list, target.width > 0 else { return target }
        return CGSize(width: target.width, height: placeRow(target.width, place: false))
    }

    private func show(_ card: NativeGalleryCard) {
        let same = card.version == shown.version
        // Another style's cover is of another size.
        if card.style != shown.style { url = nil }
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
        cover.layer.cornerRadius = card.style == .list ? 10 : 12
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
        title.font = overlaid ? look.overlayTitle : card.style == .list ? look.rowTitle : look.title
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

        showRow(card, look)

        noteSize = nil
        if let content = card.note?() {
            if let note, note.supports(content) {
                note.configuration = content
            } else {
                note?.removeFromSuperview()
                let new = content.makeContentView()
                new.isUserInteractionEnabled = false
                new.backgroundColor = .clear
                note = new
            }
            if let note, note.superview !== parent { parent.addSubview(note) }
        } else {
            note?.removeFromSuperview()
            note = nil
        }

        var spoken: [String] = []
        if let language = item.languageBadge { spoken.append(language) }
        if card.showsSiteBadge { spoken.append(item.site.badge) }
        spoken.append(item.prettyTitle)
        spoken += names
        if rating > 0 { spoken.append(String(format: "%.2f", rating)) }
        if card.style == .list {
            if item.numPages > 0 { spoken.append(String(localized: "\(item.numPages) pages")) }
            if item.site == .ehentai {
                if let category = item.category { spoken.append(category.label) }
                if let rating = item.rating, rating > 0 { spoken.append(String(format: "%.1f", rating)) }
                if let uploader = item.uploader { spoken.append(uploader) }
            }
        }
        if card.note != nil, let note = item.note { spoken.append(note) }
        accessibilityLabel = spoken.joined(separator: ", ")
        setNeedsLayout()
    }

    /// SwiftUI's `Divider`.
    private static let dividerColor = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 84 / 255, green: 84 / 255, blue: 88 / 255, alpha: 0.6)
            : UIColor(red: 60 / 255, green: 60 / 255, blue: 67 / 255, alpha: 0.29)
    }

    /// The lines under the title in the list style.
    private func showRow(_ card: NativeGalleryCard, _ look: CardLook) {
        let item = card.item, isRow = card.style == .list, onEh = isRow && item.site == .ehentai
        let hasPages = isRow && item.numPages > 0
        if hasPages {
            pagesLabel = line(pagesLabel, String(localized: "\(item.numPages) pages"), look.rowLine, .secondaryLabel)
            let icon = pagesIcon ?? UIImageView()
            if pagesIcon == nil { addSubview(icon); pagesIcon = icon }
            icon.image = look.pagesIcon
            icon.tintColor = .secondaryLabel
        }
        pagesLabel?.isHidden = !hasPages
        pagesIcon?.isHidden = !hasPages
        if onEh, let category = item.category {
            categoryPill = pill(categoryPill, category.label, look.rowCategory, .white, category.uiColor, in: self)
        }
        categoryPill?.isHidden = !(onEh && item.category != nil)
        let rating = onEh ? item.rating ?? 0 : 0
        if rating > 0, let row = card.row {
            let view = stars ?? UIImageView()
            if stars == nil { addSubview(view); stars = view }
            view.image = look.starRow(rating, size: row.stars)
        }
        stars?.isHidden = rating <= 0
        if onEh, let uploader = item.uploader { uploaderLabel = line(uploaderLabel, uploader, look.rowLine, .tertiaryLabel) }
        uploaderLabel?.isHidden = !(onEh && item.uploader != nil)
        if isRow, divider == nil {
            let new = UIView()
            new.backgroundColor = Self.dividerColor
            addSubview(new)
            divider = new
        }
        divider?.isHidden = !isRow
    }

    private func line(_ old: UILabel?, _ text: String, _ font: UIFont, _ color: UIColor) -> UILabel {
        let label = old ?? UILabel()
        if old == nil { addSubview(label) }
        label.text = text
        label.font = font
        label.textColor = color
        return label
    }

    /// Places the list style's row, and tells its height.
    @discardableResult
    private func placeRow(_ width: CGFloat, place: Bool = true) -> CGFloat {
        guard let row = shown.row else { return 130 }
        let item = shown.item
        let image = CGSize(width: 84, height: 84 / 0.72)
        let x: CGFloat = 16 + image.width + 14
        // The same room at the end as between the cover and the text.
        let inner = max(1, width - x - 14 - 16)
        let text = titleHeight(inner)
        if place { title.frame = CGRect(x: x, y: 6, width: inner, height: text) }
        var y = 6 + (titleLines <= row.titles.count ? row.titles[titleLines - 1] : text)
        if let pagesLabel, let pagesIcon, !pagesLabel.isHidden {
            y += 6
            if place {
                let icon = pagesIcon.image?.size ?? .zero
                pagesIcon.frame = CGRect(x: x, y: y + (row.pages - icon.height) / 2, width: icon.width, height: icon.height)
                pagesLabel.frame = CGRect(x: x + row.pagesInset, y: y, width: max(0, inner - row.pagesInset), height: row.pages)
            }
            y += row.pages
        }
        if item.site == .ehentai {
            y += 6
            let category: Pill? = categoryPill?.isHidden == false ? categoryPill : nil
            let starView: UIImageView? = stars?.isHidden == false ? stars : nil
            let height = max(category == nil ? 0 : row.category, starView == nil ? 0 : row.stars.height)
            var left = x
            if let category {
                let size = CGSize(width: category.label.intrinsicContentSize.width + 14, height: row.category)
                if place { category.frame = CGRect(x: left, y: y + (height - size.height) / 2, width: size.width, height: size.height) }
                left += size.width + 8
            }
            if place, let starView { starView.frame = CGRect(origin: CGPoint(x: left, y: y + (height - row.stars.height) / 2), size: row.stars) }
            y += height
            if let uploaderLabel, !uploaderLabel.isHidden {
                y += 6
                if place { uploaderLabel.frame = CGRect(x: x, y: y, width: inner, height: row.uploader) }
                y += row.uploader
            }
        }
        if let note {
            y += 6
            let height = noteHeight(inner)
            if place { note.frame = CGRect(x: x, y: y, width: inner, height: height) }
            y += height
        }
        let line = 1 / max(traitCollection.displayScale, 1)
        let height = (max(6 + image.height, y) + 6 + line) / line
        let total = height.rounded(.up) * line
        if place {
            cover.frame = CGRect(origin: CGPoint(x: 16, y: 6), size: image)
            divider?.frame = CGRect(x: x, y: total - line, width: width - x, height: line)
        }
        return total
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
        let ratio: CGFloat = shown.style == .grid ? 0.75 : item.aspectRatio
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        if shown.style == .list {
            placeRow(width)
        } else {
            cover.frame = CGRect(x: 0, y: 0, width: width, height: width / ratio)
        }
        placePicture()
        overlay?.frame = cover.bounds
        failure?.center = CGPoint(x: cover.bounds.midX, y: cover.bounds.midY)
        dot?.frame = CGRect(x: 8, y: 8, width: 10, height: 10)
        if let languagePill, !languagePill.isHidden { languagePill.frame = CGRect(origin: CGPoint(x: 6, y: 6), size: badgeSize(languagePill)) }
        if let sitePill, !sitePill.isHidden {
            let size = badgeSize(sitePill)
            sitePill.frame = CGRect(origin: CGPoint(x: cover.bounds.width - 6 - size.width, y: 6), size: size)
        }

        if shown.style == .list { return }
        if shown.style == .compact {
            let inner = width - 20
            let text = titleHeight(inner)
            let line = names.isEmpty && (ratingLabel?.isHidden ?? true) ? 0 : footerHeight
            let written = noteHeight(inner)
            if let note { note.frame = CGRect(x: 10, y: cover.bounds.height - 10 - written, width: inner, height: written) }
            let top = cover.bounds.height - 10 - text - (written > 0 ? 6 + written : 0)
            title.frame = CGRect(x: 10, y: top, width: inner, height: text)
            if line > 0 { layoutFooter(CGRect(x: 10, y: top - 6 - line, width: inner, height: line)) }
            let shadeTop = top - (line > 0 ? 6 + line : 0) - 36
            shade?.frame = CGRect(x: 0, y: shadeTop, width: width, height: cover.bounds.height - shadeTop)
        } else {
            let top = cover.frame.maxY + 6
            let text = titleHeight(width)
            title.frame = CGRect(x: 0, y: top, width: width, height: min(text, max(text, shown.fixed.titleHeight)))
            var end = top + shown.fixed.titleHeight
            if let line = shown.fixed.footerHeight {
                layoutFooter(CGRect(x: 0, y: end + 6, width: width, height: line))
                end += 6 + line
            }
            if let note { note.frame = CGRect(x: 0, y: end + 6, width: width, height: shown.fixed.noteHeight ?? noteHeight(width)) }
        }
    }

    /// How tall the note is at [width] (0: there is none).
    private func noteHeight(_ width: CGFloat) -> CGFloat {
        guard let note else { return 0 }
        if let noteSize, noteSize.width == width { return noteSize.height }
        let height = ceil(note.systemLayoutSizeFitting(CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                                                       withHorizontalFittingPriority: .required,
                                                       verticalFittingPriority: .fittingSizeLevel).height)
        noteSize = CGSize(width: width, height: height)
        return height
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
        let lines = max(1, (height / font.lineHeight).rounded())
        titleLines = Int(lines)
        if lines > 1, gap > 0.1 {
            let style = NSMutableParagraphStyle()
            style.lineSpacing = gap
            style.lineBreakStrategy = .standard
            title.attributedText = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color as Any, .paragraphStyle: style])
            title.lineBreakMode = .byTruncatingTail
            height = title.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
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

    /// The picture fills the cover; of a long one, the top shows.
    private func placePicture() {
        var frame = cover.bounds
        if shown.item.isLongCover, let size = picture.image?.size, size.width > 0 {
            frame.size.height = max(frame.height, frame.width * size.height / size.width)
        }
        picture.frame = frame
    }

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
        if let ready = ImagePipeline.shared.cache[request(next)]?.image {
            picture.image = ready
            placePicture()
            return
        }
        picture.image = nil
        let wanted = request(next)
        loading = Task { [weak self] in
            var image = try? await ImagePipeline.shared.image(for: wanted)
            if image == nil, !Task.isCancelled, let saved = DownloadManager.shared.localURL(item: item, page: 0), saved != next {
                // Without the network, a downloaded gallery shows its first page.
                image = try? await ImagePipeline.shared.image(for: ImageRequest(url: saved, processors: wanted.processors))
            }
            guard let self, !Task.isCancelled, self.url == next else { return }
            guard let image else { return self.fail(true) }
            self.picture.image = image
            self.placePicture()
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
    private func request(_ url: URL) -> ImageRequest {
        ImageRequest(url: url, processors: [.resize(width: shown.style == .list ? GalleryRow.coverWidth : CoverView.cardWidth)])
    }

    /// The card without the empty corners of its cell, for the long press.
    var preview: UITargetedPreview {
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = shown.style == .list ? .systemBackground : .clear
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
