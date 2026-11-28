import Nuke
import UIKit

enum ReaderStripImages {
    private static let maxWidth = 1400
    private static let maxHeight = 8192
    private static let thumbnail = ImageRequest.ThumbnailOptions(
        size: CGSize(width: CGFloat(maxWidth), height: CGFloat(maxHeight)), unit: .pixels, contentMode: .aspectFit
    )

    static func mayBeDownsampled(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage else { return false }
        let rotated = [UIImage.Orientation.left, .right, .leftMirrored, .rightMirrored].contains(image.imageOrientation)
        let width = rotated ? cg.height : cg.width
        let height = rotated ? cg.width : cg.height
        return width >= maxWidth - 1 || height >= maxHeight - 1
    }

    static func request(for url: URL, pipeline: ImagePipeline = .shared,
                        priority: ImageRequest.Priority = .normal) -> ImageRequest {
        processedRequest(for: url, pipeline: pipeline, priority: priority, thumbnail: thumbnail)
    }

    static func processedRequest(for url: URL, pipeline: ImagePipeline = .shared,
                                 priority: ImageRequest.Priority = .normal,
                                 processors: [any ImageProcessing] = [],
                                 thumbnail: ImageRequest.ThumbnailOptions? = nil) -> ImageRequest {
        if url.isFileURL {
            var request = ImageRequest(url: url, processors: processors, priority: priority)
            request.thumbnail = thumbnail
            return request
        }

        // The disk prefetcher saves the original URL's bytes, not the thumbnail key.
        // Use the raw-data path for I/O, then let Nuke decode the display thumbnail.
        let original = ImageRequest(url: url, priority: priority)
        var request = ImageRequest(
            id: "reader-page:\(url.absoluteString)",
            data: { try await pipeline.data(for: original).0 },
            processors: processors,
            priority: priority,
            // The nested data task owns the I/O slot and the original cache entry.
            options: [.skipDataLoadingQueue, .disableDiskCacheWrites]
        )
        request.imageID = url.absoluteString
        request.thumbnail = thumbnail
        return request
    }

    static func cachedAspectRatio(for request: ImageRequest, pipeline: ImagePipeline = .shared) -> CGFloat? {
        guard let cached = pipeline.cache[request], !cached.isPreview else { return nil }
        let size = cached.image.size
        guard size.width > 0, size.height > 0 else { return nil }
        return size.width / size.height
    }
}
