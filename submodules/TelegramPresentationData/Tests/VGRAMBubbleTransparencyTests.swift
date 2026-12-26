import XCTest
import UIKit
import TelegramCore
@testable import TelegramPresentationData

/// Exercises the production rasterizer, its stretch caps and its actual cache key.
/// The synthetic photo is just a set of contrasting RGB tiles, not user data.
final class VGRAMBubbleTransparencyTests: XCTestCase {
    private let corners = PresentationChatBubbleCorners(mainRadius: 16.0, auxiliaryRadius: 5.0, mergeBubbleCorners: true)
    private let shapes: [MessageBubbleImageNeighbors] = [.none, .top(side: false), .top(side: true), .bottom, .both, .side, .extracted]
    private let flat: TelegramWallpaper = .color(0x000000)
    private let photo: TelegramWallpaper = .image([], WallpaperSettings())
    private let gradient: TelegramWallpaper = .gradient(TelegramWallpaper.Gradient(id: nil, colors: [0xc05cbd, 0x52bbfa], settings: WallpaperSettings()))

    private func bubble(_ wallpaper: TelegramWallpaper, incoming: Bool, shape: MessageBubbleImageNeighbors, color: UIColor, knockout: Bool, mask: Bool = false, outline: Bool = false, tail: Bool = true) -> UIImage {
        return messageBubbleImage(maxCornerRadius: 16.0, minCornerRadius: 5.0, incoming: incoming, fillColor: color, strokeColor: UIColor(white: 0.6, alpha: 0.65), neighbors: shape, shadow: nil, wallpaper: wallpaper, knockout: knockout, mask: mask, extendedEdges: true, onlyOutline: outline, tail: tail)
    }

    private func render(_ size: CGSize, opaque: Bool = false, _ body: (UIGraphicsImageRendererContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = opaque
        return UIGraphicsImageRenderer(size: size, format: format).image(actions: body)
    }

    private func pixel(_ image: UIImage, _ x: Int, _ y: Int) -> [UInt8] {
        let cropped = image.cgImage!.cropping(to: CGRect(x: CGFloat(x), y: CGFloat(y), width: 1, height: 1))!
        var bytes = [UInt8](repeating: 0, count: 4)
        bytes.withUnsafeMutableBytes { buffer in
            let context = CGContext(data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return bytes
    }

    func testAccountSwitchDoesNotReuseFlatWallpaperCache() {
        let a = PresentationResourcesChat.principalGraphicsKey(wallpaper: self.flat, bubbleCorners: self.corners)
        let b = PresentationResourcesChat.principalGraphicsKey(wallpaper: self.photo, bubbleCorners: self.corners)
        XCTAssertNotEqual(a, b)
        XCTAssertEqual(a, PresentationResourcesChat.principalGraphicsKey(wallpaper: self.flat, bubbleCorners: self.corners))
        XCTAssertEqual(b, PresentationResourcesChat.principalGraphicsKey(wallpaper: self.gradient, bubbleCorners: self.corners))
        // Repeated arbitrary custom flat RGB values have no pixels in the cache.
        XCTAssertEqual(a, PresentationResourcesChat.principalGraphicsKey(wallpaper: .color(0x7080ff), bubbleCorners: self.corners))
        XCTAssertNotEqual(a, PresentationResourcesChat.principalGraphicsKey(wallpaper: .color(0xffffff), bubbleCorners: self.corners))
    }

    func testRasterizerNeverPaintsOldWallpaperIntoOuterPixels() {
        for incoming in [false, true] {
            for shape in self.shapes {
                for tail in [false, true] {
                    for outline in [false, true] {
                        // Even the legacy knockout path must make wallpaper-independent
                        // pixels. The current foreground uses a shape-only fallback.
                        let colors: [UIColor] = [.black, .white, UIColor(red: 0.21, green: 0.29, blue: 0.47, alpha: 1)]
                        for color in colors {
                            let a = self.bubble(self.flat, incoming: incoming, shape: shape, color: color, knockout: true, outline: outline, tail: tail)
                            let b = self.bubble(self.photo, incoming: incoming, shape: shape, color: color, knockout: true, outline: outline, tail: tail)
                            let c = self.bubble(self.flat, incoming: incoming, shape: shape, color: color, knockout: true, outline: outline, tail: tail)
                            XCTAssertEqual(a.pngData(), b.pngData())
                            XCTAssertEqual(a.pngData(), c.pngData())
                            XCTAssertEqual(self.pixel(a, 0, 0)[3], 0)
                        }
                    }
                }
            }
        }
    }

    func testActualStretchedMaskAndFlatFallbackPreserveContrastingPhotoCorners() {
        for incoming in [false, true] {
            for shape in self.shapes {
                for tail in [false, true] {
                    for size in [CGSize(width: 120, height: 48), CGSize(width: 168, height: 160)] {
                        let bounds = CGRect(origin: .zero, size: size)
                        let wallpaper = self.render(size, opaque: true) { _ in
                            UIColor.systemPink.setFill()
                            UIRectFill(bounds)
                            UIColor.systemTeal.setFill()
                            UIRectFill(CGRect(x: size.width / 2, y: 0, width: size.width / 2, height: size.height))
                        }
                        let silhouette = self.bubble(self.flat, incoming: incoming, shape: shape, color: .black, knockout: true, mask: true, tail: tail)
                        let masked = self.render(size) { _ in
                            UIColor.black.setFill()
                            UIRectFill(bounds)
                            silhouette.draw(in: bounds, blendMode: .destinationIn, alpha: 1)
                        }
                        let fallback = self.bubble(self.photo, incoming: incoming, shape: shape, color: .black, knockout: false, tail: tail)
                        for overlay in [masked, fallback] {
                            let result = self.render(size, opaque: true) { _ in
                                wallpaper.draw(in: bounds)
                                overlay.draw(in: bounds)
                            }
                            let w = Int(size.width)
                            let h = Int(size.height)
                            for (x,y) in [(0,0), (w-1,0), (0,h-1), (w-1,h-1)] {
                                XCTAssertEqual(self.pixel(result, x, y), self.pixel(wallpaper, x, y))
                            }
                            XCTAssertEqual(Array(self.pixel(result, w/2, h/2).prefix(3)), [0,0,0])
                        }
                    }
                }
            }
        }
    }
}