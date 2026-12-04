// MARK: VGram — item 257: the ghost drawn everywhere ghost mode shows (header button, menus, VGRAM settings).
// Shape from AyuGram iOS by mapix (GPL-2.0).
import Foundation
import UIKit

private var vgGhostGlyphCache: [String: UIImage] = [:]

/// A ghost in `color`, `side` points square; filled with cut-out eyes, or an outline with filled eyes.
public func vgGhostGlyph(side: CGFloat, color: UIColor, filled: Bool) -> UIImage {
    let key = "\(side)|\(filled)|\(color.description)"
    if let cached = vgGhostGlyphCache[key] {
        return cached
    }
    let format = UIGraphicsImageRendererFormat()
    format.opaque = false
    let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { rendererContext in
        let context = rendererContext.cgContext
        // The design is 30 x 30 with the ghost between 8.4 and 21.6 across and 6.8 and 23.2 down
        let scale = side / 19.0
        context.translateBy(x: side / 2.0 - 15.0 * scale, y: side / 2.0 - 15.0 * scale)
        context.scaleBy(x: scale, y: scale)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 8.4, y: 21.0))
        path.addLine(to: CGPoint(x: 8.4, y: 13.4))
        path.addArc(withCenter: CGPoint(x: 15.0, y: 13.4), radius: 6.6, startAngle: .pi, endAngle: 0.0, clockwise: true)
        path.addLine(to: CGPoint(x: 21.6, y: 21.0))
        for x in [19.4, 15.0, 10.6] as [CGFloat] {
            path.addArc(withCenter: CGPoint(x: x, y: 21.0), radius: 2.2, startAngle: 0.0, endAngle: .pi, clockwise: true)
        }
        path.close()
        let eyes = [CGRect(x: 11.8, y: 12.2, width: 2.4, height: 3.6), CGRect(x: 16.2, y: 12.2, width: 2.4, height: 3.6)]
        context.setStrokeColor(color.cgColor)
        context.setFillColor(color.cgColor)
        context.setLineWidth(1.66)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.addPath(path.cgPath)
        if filled {
            context.drawPath(using: .fillStroke)
            context.setBlendMode(.clear)
            for eye in eyes {
                context.fillEllipse(in: eye)
            }
        } else {
            context.strokePath()
            for eye in eyes {
                context.fillEllipse(in: eye)
            }
        }
    }
    vgGhostGlyphCache[key] = image
    return image
}
