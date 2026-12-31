import Nuke
import NukeUI
import SwiftUI

enum RemoteImageLoadState: Equatable {
    case loading, ready(CGSize), failed
}

/// An image from the network, cached on disk (Nuke), with a neutral
/// placeholder while loading.
struct RemoteImage: View {
    let url: URL?
    var contentMode: ContentMode = .fill
    /// Decode at this width (points) to save memory; nil keeps full size.
    var targetWidth: CGFloat? = 400
    var blur: Bool = false
    /// Where to load the image from when [url] fails (asked only then).
    var fallback: (() -> URL?)? = nil
    /// Reader pages need an explicit recovery action without leaving their scroll position.
    var retryOnFailure = false
    /// Allows continuous reading to share its display request with image preparation.
    var makeRequest: ((URL) -> ImageRequest)? = nil
    var enhancement: ReaderImageEnhancement? = nil
    var enhanceNow = false
    /// A reader page: the pixels it shows in (it fills its place exactly).
    var fit: PixelFit? = nil
    /// Shown while it loads (a reader page's thumbnail, already in memory), instead of an empty box.
    var placeholder: UIImage? = nil
    var onLoadState: ((RemoteImageLoadState) -> Void)? = nil
    @State private var attempt = 0
    /// The picture couldn't be loaded: it is loaded again when the network comes back.
    @State private var failed = false
    @Environment(\.privacyMode) private var privacy

    var body: some View {
        LazyImage(request: request) { state in
            if let image = state.image {
                Group {
                    if enhancement != nil || fit != nil, let original = state.imageContainer?.image {
                        ReaderRemoteImage(original: original, enhancement: enhancement, active: enhanceNow,
                                          fit: fit, contentMode: contentMode)
                    } else {
                        image.resizable().aspectRatio(contentMode: contentMode)
                    }
                }
                .blur(radius: blur ? 18 : privacy == .blurImages || privacy == .blurContent ? 28 : 0, opaque: true)
                .transition(.opacity)
                .onAppear { onLoadState?(.ready(state.imageContainer?.image.size ?? .zero)) }
            } else if state.error != nil, let other = fallback?(), other != url {
                RemoteImage(url: other, contentMode: contentMode, targetWidth: targetWidth, blur: blur,
                            retryOnFailure: retryOnFailure, makeRequest: makeRequest,
                            enhancement: enhancement, enhanceNow: enhanceNow, fit: fit, onLoadState: onLoadState)
            } else if state.error != nil {
                Rectangle()
                    .fill(.quaternary)
                    .onAppear { failed = true; onLoadState?(.failed) }
                    .overlay {
                        VStack(spacing: 12) {
                            Image(systemName: "photo")
                                .font(.title3)
                                .foregroundStyle(.tertiary)
                            if retryOnFailure {
                                // A reader page, where it is: loaded again from the start.
                                Button("Reload Page", systemImage: "arrow.clockwise") {
                                    failed = false
                                    if let url { ImagePipeline.shared.cache.removeCachedData(for: ImageRequest(url: url)) }
                                    onLoadState?(.loading)
                                    attempt += 1
                                }
                                    .buttonStyle(.bordered)
                                    .buttonBorderShape(.capsule)
                                    .frame(minHeight: 44)
                            }
                        }
                    }
            } else if let placeholder {
                Image(uiImage: placeholder).resizable().aspectRatio(contentMode: contentMode)
            } else {
                Rectangle().fill(.quaternary.opacity(0.6))
            }
        }
        .onStart { _ in onLoadState?(.loading) }
        .onCompletion { result in
            if case .success(let response) = result { onLoadState?(.ready(response.image.size)) }
        }
        .id(attempt)
        .onChange(of: Connectivity.shared.restored) {
            guard failed else { return }
            failed = false
            attempt += 1
        }
        .animation(.easeOut(duration: 0.2), value: url)
    }

    private var request: ImageRequest? {
        guard let url else { return nil }
        if let makeRequest { return makeRequest(url) }
        var processors: [any ImageProcessing] = []
        if let targetWidth {
            processors.append(.resize(width: targetWidth))
        }
        return ImageRequest(url: url, processors: processors)
    }
}

private struct ReaderRemoteImage: View {
    let original: UIImage
    let enhancement: ReaderImageEnhancement?
    let active: Bool
    let fit: PixelFit?
    let contentMode: ContentMode
    @State private var result: (ReaderImageEnhancement, UIImage)?
    @State private var fitted: (FitID, UIImage)?

    private struct FitID: Equatable {
        let fit: PixelFit
        let source: ObjectIdentifier
    }

    var body: some View {
        let prepared = enhancement.flatMap { (result?.0 == $0 ? result?.1 : nil) ?? $0.cached(original) }
        let source = prepared ?? original
        let id = fit.map { FitID(fit: $0, source: ObjectIdentifier(source)) }
        let exact = fit.flatMap { PixelFitter.shared.cached(source, $0) } ?? (id != nil && fitted?.0 == id ? fitted?.1 : nil)
        Group {
            if fit != nil {
                Image(uiImage: exact ?? source).resizable()
            } else {
                Image(uiImage: source).resizable().aspectRatio(contentMode: contentMode)
            }
        }
        .task(id: active ? enhancement : nil) {
            guard active, prepared == nil, let enhancement,
                  let image = await enhancement.enhance(original), !Task.isCancelled else { return }
            result = (enhancement, image)
        }
        .task(id: id) {
            guard let id, let image = await PixelFitter.shared.make(source, id.fit), !Task.isCancelled else { return }
            fitted = (id, image)
        }
    }
}

enum ImageSetup {
    /// Disk-cached pipeline for covers and pages.
    static func configure() {
        var configuration = ImagePipeline.Configuration.withDataCache(
            name: "com.atlanyuey.aenht.images",
            sizeLimit: 600 * 1024 * 1024
        )
        // E-Hentai reader pages (ehpage://) are looked up before loading.
        configuration.dataLoader = EhPageDataLoader()
        ImagePipeline.shared = ImagePipeline(configuration: configuration)
    }

    static func clearCache() {
        ImagePipeline.shared.cache.removeAll()
        URLCache.shared.removeAllCachedResponses()
    }

    static var diskUsage: Int {
        (ImagePipeline.shared.configuration.dataCache as? DataCache)?.totalSize ?? 0
    }
}
