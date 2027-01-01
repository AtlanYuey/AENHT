import UIKit

/// The pixels a reader page shows in, and its picture made in exactly those:
/// scaled on screen, the dots of a screentone beat against the pixels and a
/// grid shows over the page.
struct PixelFit: Hashable, Sendable {
    /// The page (and how it was prepared).
    let key: String
    /// The room it has, in pixels; without a height it is a row of the strip, as wide as it says;
    /// without a width, a column of the strip that goes sideways, as high as it says.
    let width: Int?
    let height: Int?
    /// The strip: the page's shape as the gallery lists it (see [rowRatio]).
    var listedRatio: CGFloat = 0

    /// A row of the strip keeps the listed shape when the picture's is as good
    /// as that: the pages after it don't move when it arrives.
    static func rowRatio(listed: CGFloat, actual: CGFloat?) -> CGFloat {
        let listed = listed.isFinite && listed > 0 ? listed : 0.7
        guard let actual, actual.isFinite, actual > 0 else { return listed }
        return abs(actual / listed - 1) < 0.015 ? listed : actual
    }

    /// The height of a row [width] pixels wide.
    static func rowHeight(width: Int, ratio: CGFloat) -> Int {
        max(1, Int((CGFloat(width) / ratio).rounded()))
    }

    /// The width of a column of the strip [height] pixels high.
    static func columnWidth(height: Int, ratio: CGFloat) -> Int {
        max(1, Int((CGFloat(height) * ratio).rounded()))
    }

    /// The size a picture of [source] pixels is made in; nil when it stays as
    /// it is (much enlarged, or too large to keep).
    func size(for source: CGSize) -> (width: Int, height: Int)? {
        guard width ?? 2 > 1, height ?? 2 > 1, source.width >= 16, source.height >= 16 else { return nil }
        let out: (width: Int, height: Int)
        let ratio = Self.rowRatio(listed: listedRatio, actual: source.width / source.height)
        guard let width else {
            guard let height else { return nil }
            return Self.worthwhile((Self.columnWidth(height: height, ratio: ratio), height), of: source)
        }
        if let height {
            let scale = min(CGFloat(width) / source.width, CGFloat(height) / source.height)
            out = (Self.centered(source.width * scale, in: width), Self.centered(source.height * scale, in: height))
        } else {
            out = (width, Self.rowHeight(width: width, ratio: ratio))
        }
        return Self.worthwhile(out, of: source)
    }

    private static func worthwhile(_ size: (width: Int, height: Int), of source: CGSize) -> (width: Int, height: Int)? {
        guard CGFloat(size.width) <= source.width * 1.5, size.width * size.height <= 20_000_000 else { return nil }
        return size
    }

    /// A length in pixels with as many of them left on both sides of it.
    static func centered(_ length: CGFloat, in room: Int) -> Int {
        let value = min(room, max(1, Int(length.rounded())))
        return (room - value) % 2 == 0 ? value : value + 1
    }
}

/// Makes the pages' pictures in the pixels they show in, and keeps the last ones.
actor PixelFitter {
    static let shared = PixelFitter()

    // NSCache supports concurrent lookups: a page prepared ahead shows right with its first frame.
    private nonisolated(unsafe) let memory = NSCache<NSString, UIImage>()
    private var making: [String: Task<UIImage?, Never>] = [:]

    init() {
        memory.countLimit = 16
        memory.totalCostLimit = Int(min(ProcessInfo.processInfo.physicalMemory / 12, 256 * 1024 * 1024))
    }

    nonisolated func forget() { memory.removeAllObjects() }

    private struct Plan: @unchecked Sendable {
        let picture: CGImage
        let width: Int
        let height: Int
        let name: String
    }

    private nonisolated static func plan(_ image: UIImage, _ fit: PixelFit) -> Plan? {
        guard image.imageOrientation == .up, let picture = image.cgImage,
              let size = fit.size(for: CGSize(width: picture.width, height: picture.height)) else { return nil }
        // Nothing to do: it has those pixels already.
        guard picture.width != size.width || picture.height != size.height else { return nil }
        return Plan(picture: picture, width: size.width, height: size.height,
                    name: "\(fit.key)|\(picture.width)x\(picture.height)|\(size.width)x\(size.height)")
    }

    nonisolated func cached(_ image: UIImage, _ fit: PixelFit) -> UIImage? {
        guard let plan = Self.plan(image, fit) else { return nil }
        return memory.object(forKey: plan.name as NSString)
    }

    /// [image] in the pixels it shows in; nil when it's best shown as it is.
    func make(_ image: UIImage, _ fit: PixelFit, ahead: Bool = false) async -> UIImage? {
        guard !Task.isCancelled, let plan = Self.plan(image, fit) else { return nil }
        if let ready = memory.object(forKey: plan.name as NSString) { return ready }
        if let running = making[plan.name] { return await running.value }
        let task = Task.detached(priority: ahead ? .utility : .userInitiated) { Self.render(plan) }
        making[plan.name] = task
        let result = await task.value
        making[plan.name] = nil
        if let result {
            memory.setObject(result, forKey: plan.name as NSString, cost: plan.width * plan.height * 4)
        }
        return result
    }

    private nonisolated static func render(_ plan: Plan) -> UIImage? {
        let picture = plan.picture
        let space = picture.colorSpace.flatMap { $0.model == .rgb && $0.supportsOutput ? $0 : nil } ?? CGColorSpace(name: CGColorSpace.sRGB)!
        // The screen's own order of the channels.
        let layout = CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        guard let source = CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: space, bitmapInfo: layout),
              let output = CGContext(data: nil, width: plan.width, height: plan.height, bitsPerComponent: 8,
                                     bytesPerRow: 0, space: space, bitmapInfo: layout) else { return nil }
        source.interpolationQuality = .none
        source.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        guard let from = source.data, let to = output.data,
              aenht_resample(from.assumingMemoryBound(to: UInt8.self), Int32(picture.width), Int32(picture.height), Int32(source.bytesPerRow),
                             to.assumingMemoryBound(to: UInt8.self), Int32(plan.width), Int32(plan.height), Int32(output.bytesPerRow),
                             0, Int32(plan.height)) == 1,
              let made = output.makeImage() else { return nil }
        let image = UIImage(cgImage: made)
        return image.preparingForDisplay() ?? image
    }
}
