import XCTest
import AppKit
@testable import MusicNotch

final class PaletteTests: XCTestCase {
    /// An image that is mostly `main`, with a small patch of a more vivid `detail`.
    private func image(main: NSColor, detail: NSColor) -> CGImage {
        let ctx = CGContext(data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(main.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 40, height: 40))
        ctx.setFillColor(detail.cgColor); ctx.fill(CGRect(x: 0, y: 0, width: 6, height: 6))
        return ctx.makeImage()!
    }

    private func hue(_ c: NSColor) -> CGFloat {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        c.usingColorSpace(.deviceRGB)!.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return h
    }

    func testTheCoversMainColourBeatsASmallVividDetail() {
        let orange = NSColor(deviceHue: 0.08, saturation: 0.7, brightness: 0.8, alpha: 1)
        let blue = NSColor(deviceHue: 0.62, saturation: 1, brightness: 1, alpha: 1)
        let picked = Palette.vividColor(of: image(main: orange, detail: blue))
        XCTAssertEqual(hue(picked), 0.08, accuracy: 0.03)
    }

    func testGreyCoverFallsBackToWhite() {
        let grey = NSColor(deviceWhite: 0.5, alpha: 1)
        XCTAssertEqual(Palette.vividColor(of: image(main: grey, detail: grey)), .white)
    }
}
