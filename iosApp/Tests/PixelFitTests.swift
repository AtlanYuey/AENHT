import UIKit
import XCTest

final class PixelFitTests: XCTestCase {
    /// The pixels of [image], one channel.
    private func pixels(_ image: UIImage) throws -> (values: [Double], width: Int, height: Int) {
        let picture = try XCTUnwrap(image.cgImage)
        let context = try XCTUnwrap(CGContext(data: nil, width: picture.width, height: picture.height, bitsPerComponent: 8,
                                              bytesPerRow: picture.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.draw(picture, in: CGRect(x: 0, y: 0, width: picture.width, height: picture.height))
        let bytes = try XCTUnwrap(context.data).assumingMemoryBound(to: UInt8.self)
        return ((0..<picture.width * picture.height).map { Double(bytes[$0 * 4]) }, picture.width, picture.height)
    }

    /// A gray made of dots about [period] pixels apart.
    private func screentone(_ side: Int, period: Double) -> UIImage {
        let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
        let bytes = context.data!.assumingMemoryBound(to: UInt8.self)
        for y in 0..<side {
            for x in 0..<side {
                let u = Double(x + y) * 0.7071 * 2 * .pi / period, v = Double(y - x) * 0.7071 * 2 * .pi / period
                let value = UInt8(min(255, max(0, 127 + 220 * ((cos(u) + cos(v)) / 2 - 0.1))))
                for channel in 0..<4 { bytes[(y * side + x) * 4 + channel] = value }
            }
        }
        return UIImage(cgImage: context.makeImage()!)
    }

    /// How much the brightness seen goes up and down over an even tone, in percent.
    private func unevenness(_ image: UIImage) throws -> Double {
        let (values, width, height) = try pixels(image)
        let light = values.map { pow($0 / 255, 2.2) }
        let block = 24
        var seen: [Double] = []
        for top in stride(from: 8, to: height - block - 8, by: 6) {
            for left in stride(from: 8, to: width - block - 8, by: 6) {
                var sum = 0.0, weights = 0.0
                for y in 0..<block {
                    for x in 0..<block {
                        let w = pow(sin(.pi * (Double(x) + 0.5) / Double(block)) * sin(.pi * (Double(y) + 0.5) / Double(block)), 2)
                        sum += w * light[(top + y) * width + left + x]
                        weights += w
                    }
                }
                seen.append(sum / weights)
            }
        }
        return (seen.max()! - seen.min()!) / (seen.reduce(0, +) / Double(seen.count)) * 100
    }

    func testScreentoneStaysEven() async throws {
        let page = screentone(300, period: 2.6)
        for width in [295, 276, 165] {
            let fit = PixelFit(key: "tone", width: width, height: nil, listedRatio: 1)
            let made = await PixelFitter.shared.make(page, fit)
            let image = try XCTUnwrap(made)
            XCTAssertEqual(image.size, CGSize(width: width, height: width))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let plain = UIGraphicsImageRenderer(size: image.size, format: format).image { context in
                context.cgContext.interpolationQuality = .low
                page.draw(in: CGRect(origin: .zero, size: image.size))
            }
            let even = try unevenness(image), before = try unevenness(plain)
            print("screentone \(width): \(before) -> \(even)")
            XCTAssertLessThan(even, 14, "\(width) pixels wide")
        }
    }

    func testMadeOnceAndForgotten() async throws {
        let page = screentone(200, period: 5)
        let fit = PixelFit(key: "once", width: 180, height: 400)
        XCTAssertNil(PixelFitter.shared.cached(page, fit))
        let made = await PixelFitter.shared.make(page, fit)
        XCTAssertNotNil(made)
        XCTAssertTrue(PixelFitter.shared.cached(page, fit) === made)
        PixelFitter.shared.forget()
        XCTAssertNil(PixelFitter.shared.cached(page, fit))
    }

    func testSizes() {
        // A page in a view: as large as fits, as many pixels left on both sides.
        let page = PixelFit(key: "", width: 1179, height: 2556).size(for: CGSize(width: 1280, height: 1820))
        XCTAssertEqual(page?.width, 1179)
        XCTAssertEqual(page.map { ($0.height - 2556) % 2 }, 0)
        // Much smaller pictures stay as they are.
        XCTAssertNil(PixelFit(key: "", width: 1179, height: 2556).size(for: CGSize(width: 240, height: 340)))
        // A row of the strip keeps the listed shape when that's about right, and takes the picture's otherwise.
        XCTAssertEqual(PixelFit.rowRatio(listed: 0.7, actual: 0.703), 0.7)
        XCTAssertEqual(PixelFit.rowRatio(listed: 0.7, actual: 0.5), 0.5)
        XCTAssertEqual(PixelFit.rowRatio(listed: 0.7, actual: nil), 0.7)
        XCTAssertEqual(PixelFit.rowRatio(listed: .nan, actual: nil), 0.7)
        let column = PixelFit(key: "", width: nil, height: 1500, listedRatio: 0.7).size(for: CGSize(width: 1280, height: 1820))
        XCTAssertEqual(column?.width, 1050)
        XCTAssertEqual(column?.height, 1500)
        let row = PixelFit(key: "", width: 1182, height: nil, listedRatio: 0.7).size(for: CGSize(width: 1280, height: 1820))
        XCTAssertEqual(row?.width, 1182)
        XCTAssertEqual(row?.height, PixelFit.rowHeight(width: 1182, ratio: 0.7))
    }
}
