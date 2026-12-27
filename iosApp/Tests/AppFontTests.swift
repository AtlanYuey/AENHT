import SwiftUI
import XCTest

/// Settings › Appearance › Font: the styles draw in the chosen font, in their own weights.
@MainActor
final class AppFontTests: XCTestCase {
    private var file: URL { Bundle(for: Self.self).url(forResource: "sample-variable", withExtension: "ttf")! }

    override func tearDown() { AppFont.shared.family = nil }

    /// How much ink [font] uses for the same letters.
    private func ink(_ font: Font) -> Double {
        let renderer = ImageRenderer(content: Text("Habegnorst").font(font).foregroundStyle(.black).background(.white).fixedSize())
        renderer.scale = 4
        guard let image = renderer.cgImage else { XCTFail("no image"); return 0 }
        var pixels = [UInt8](repeating: 255, count: image.width * image.height)
        let context = CGContext(data: &pixels, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width,
                                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return pixels.reduce(0) { $0 + Double(255 - $1) } / 255
    }

    func testAVariableFontHasTheStylesWeights() throws {
        let system = ink(.body)
        XCTAssertEqual(AppFont.register(file), "AtlanYuey Sans SC Variable")
        AppFont.shared.family = "AtlanYuey Sans SC Variable"
        let regular = ink(.body), medium = ink(.body.weight(.medium)), semibold = ink(.headline), bold = ink(.body.weight(.bold))
        XCTAssertNotEqual(system, regular, accuracy: 0.5)
        XCTAssertGreaterThan(medium, regular * 1.03)
        XCTAssertGreaterThan(semibold, medium * 1.03)
        XCTAssertGreaterThan(bold, semibold * 1.03)
        XCTAssertEqual(ink(.body.bold()), bold, accuracy: bold * 0.02)
    }

    func testUIKitGetsTheSameFont() {
        XCTAssertEqual(AppFont.shared.uiFont(size: 13, weight: .medium), UIFont.systemFont(ofSize: 13, weight: .medium))
        AppFont.shared.family = AppFont.register(file)
        XCTAssertEqual(AppFont.shared.uiFont(size: 13, weight: .medium).familyName, "AtlanYuey Sans SC Variable")
    }

    func testAFileThatIsNoFont() throws {
        let text = FileManager.default.temporaryDirectory.appendingPathComponent("no-font.ttf")
        try Data("not a font".utf8).write(to: text)
        XCTAssertNil(AppFont.register(text))
    }
}
