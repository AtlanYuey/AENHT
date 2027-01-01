import Nuke
import UIKit

struct ReaderImageOptions: Equatable {
    let viewport: CGSize
    let displayScale: CGFloat
    let crop: Bool
    let mode: SuperResolutionMode
    let model: SuperResolutionModel

    func enhancement(for url: URL, continuous: Bool = false, pagesPerTurn: Int = 1) -> ReaderImageEnhancement? {
        guard mode != .off, viewport.width > 1, viewport.height > 1 else { return nil }
        let target: CGSize
        if continuous {
            // A strip fits the viewport width and continues below the screen.
            target = CGSize(width: viewport.width, height: .greatestFiniteMagnitude)
        } else if pagesPerTurn == 2 {
            target = CGSize(width: max(1, (viewport.width - 6 * displayScale) / 2), height: viewport.height)
        } else {
            target = viewport
        }
        let style = continuous ? "|strip" : (crop ? "|crop" : "")
        return ReaderImageEnhancement(key: url.absoluteString + style, target: target,
                                      mode: mode, model: model, stripThumbnail: continuous)
    }
}

extension ReaderImageOptions {
    /// The pixels the page (or the two pages side by side) at [urls] shows in, in a view of [size] points.
    func fit(for urls: [URL], in size: CGSize) -> PixelFit {
        PixelFit(key: urls.map(\.absoluteString).joined(separator: "+") + (crop ? "|crop" : ""),
                 width: Int((size.width * displayScale).rounded()), height: Int((size.height * displayScale).rounded()))
    }

    /// The pixels of a row of the strip, [size] points wide (high, in one that goes sideways).
    func stripFit(for page: ReaderPage, size: CGFloat, sideways: Bool) -> PixelFit? {
        guard let url = page.url, size > 1 else { return nil }
        let pixels = Int((size * displayScale).rounded())
        return PixelFit(key: url.absoluteString + "|strip", width: sideways ? nil : pixels, height: sideways ? pixels : nil,
                        listedRatio: page.aspectRatio)
    }
}

struct ReaderImageEnhancement: Equatable {
    let key: String
    let target: CGSize
    let mode: SuperResolutionMode
    let model: SuperResolutionModel
    let stripThumbnail: Bool

    private func eligible(_ image: UIImage) -> Bool {
        // Automatic mode should not sharpen a large source just because its
        // strip preview was reduced to the decoder's memory limit.
        mode != .auto || !stripThumbnail || !ReaderStripImages.mayBeDownsampled(image)
    }

    func cached(_ image: UIImage) -> UIImage? {
        guard eligible(image) else { return nil }
        return SuperResolver.shared.cached(image, key: key, target: target, mode: mode, kind: model)
    }

    func enhance(_ image: UIImage, ahead: Bool = false) async -> UIImage? {
        guard eligible(image) else { return nil }
        return await SuperResolver.shared.enhance(image, key: key, target: target, mode: mode, kind: model, ahead: ahead)
    }
}

/// Prepares two upcoming page turns (up to four distinct images) in the same caches as the reader.
@MainActor
final class ReaderImagePreparation {
    static let turns = 2

    /// Pages to have ready ahead of auto scroll at [secondsPerScreen]: about
    /// eight seconds of it (two pages at least, ten at most), so a fast scroll
    /// never reaches a page that is still being loaded or decoded.
    static func ahead(autoScrolling: Bool, secondsPerScreen: Double) -> Int {
        guard autoScrolling, secondsPerScreen.isFinite, secondsPerScreen > 0 else { return turns }
        return min(10, max(turns, Int((8 / secondsPerScreen).rounded(.up)) + 1))
    }

    struct Item {
        let request: ImageRequest
        let enhancement: ReaderImageEnhancement?
        var fit: PixelFit?
    }

    private let pipeline: ImagePipeline
    private let prefetcher: ImagePrefetcher
    private var upcoming: [Item] = []
    private var keys: [ImageCacheKey] = []
    private var enhancementTask: Task<Void, Never>?

    init(pipeline: ImagePipeline = .shared) {
        self.pipeline = pipeline
        prefetcher = ImagePrefetcher(pipeline: pipeline, destination: .memoryCache, maxConcurrentRequestCount: 1)
        prefetcher.didComplete = { [weak self] in self?.prepareDisplay() }
    }

    func prepare(_ items: [Item]) {
        var seen: Set<ImageCacheKey> = []
        let next = items.filter { seen.insert(pipeline.cache.makeImageCacheKey(for: $0.request)).inserted }
        let nextKeys = next.map { pipeline.cache.makeImageCacheKey(for: $0.request) }
        guard nextKeys != keys || next.map(\.enhancement) != upcoming.map(\.enhancement)
            || next.map(\.fit) != upcoming.map(\.fit) else { return }
        enhancementTask?.cancel()
        let stale = zip(keys, upcoming).filter { !seen.contains($0.0) }.map { $0.1.request }
        prefetcher.stopPrefetching(with: stale)
        upcoming = next
        keys = nextKeys
        prefetcher.startPrefetching(with: next.map(\.request))
    }

    func stop() {
        prefetcher.stopPrefetching()
        enhancementTask?.cancel()
        enhancementTask = nil
        upcoming = []
        keys = []
    }

    private func prepareDisplay() {
        enhancementTask?.cancel()
        let items = upcoming
        let pipeline = pipeline
        enhancementTask = Task(priority: .utility) {
            // Every page in the pixels it shows in (quick) before the enhancements.
            for item in items {
                guard !Task.isCancelled else { return }
                guard let fit = item.fit, let original = pipeline.cache[item.request], !original.isPreview else { continue }
                _ = await PixelFitter.shared.make(original.image, fit, ahead: true)
            }
            for item in items {
                guard !Task.isCancelled else { return }
                guard let enhancement = item.enhancement,
                      let original = pipeline.cache[item.request], !original.isPreview,
                      let enhanced = await enhancement.enhance(original.image, ahead: true) else { continue }
                if let fit = item.fit { _ = await PixelFitter.shared.make(enhanced, fit, ahead: true) }
            }
        }
    }

    deinit { enhancementTask?.cancel() }
}
