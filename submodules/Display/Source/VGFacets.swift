import UIKit

extension VGMaterial {
    private static let tiles: NSCache<NSString, UIImage> = {
        let cache = NSCache<NSString, UIImage>()
        cache.totalCostLimit = 12 * 1024 * 1024
        return cache
    }()

    /// A cut around the aperture. Longer plates get two unequal girdle facets on each long edge.
    private func ring(_ rect: CGRect, radius: CGFloat, twist: CGFloat, flat: Bool) -> [CGPoint] {
        let r = min(radius, min(rect.width, rect.height) / 2)
        var points: [CGPoint] = []
        let along = rect.width > rect.height * 1.7
        let n = flat ? 1 : (along ? 2 : 3)
        for corner in 0..<4 {
            let right = corner == 0 || corner == 1
            let bottom = corner == 1 || corner == 2
            let x = right ? rect.maxX - r : rect.minX + r
            let y = bottom ? rect.maxY - r : rect.minY + r
            for index in 0...n {
                let t = (CGFloat(index) + twist) / CGFloat(n)
                let angle = (CGFloat(corner - 1) + t) * .pi / 2
                points.append(CGPoint(x: x + cos(angle) * r, y: y + sin(angle) * r))
            }
            if along && (corner == 1 || corner == 3) {
                let sign: CGFloat = bottom ? -1 : 1
                let h = bottom ? rect.maxY : rect.minY
                for fraction: CGFloat in [-0.28, 0.13] {
                    points.append(CGPoint(x: rect.midX + rect.width * sign * (fraction + twist * 0.35), y: h + sign * twist * 3))
                }
            }
        }
        return points
    }

    private func polygon(_ points: [CGPoint]) -> UIBezierPath {
        let path = UIBezierPath()
        guard let start = points.first else { return path }
        path.move(to: start)
        for p in points.dropFirst() { path.addLine(to: p) }
        path.close()
        return path
    }

    func outline(_ rect: CGRect, radius: CGFloat, surface: VGQuartz.Surface) -> UIBezierPath {
        if self == .aurora || surface == .selection || surface == .incoming {
            return UIBezierPath(roundedRect: rect, cornerRadius: radius)
        }
        return polygon(ring(rect, radius: radius, twist: 0, flat: surface == .badge && rect.width > 2 * rect.height))
    }

    func texture(_ size: CGSize, radius: CGFloat, surface: VGQuartz.Surface, dark: Bool) -> UIImage {
        let key = "\(rawValue)/\(surface.rawValue)/\(size)/\(radius)/\(dark)" as NSString
        if let found = Self.tiles.object(forKey: key) { return found }
        let avatar = surface == .avatar
        let badge = surface == .badge
        let lens = surface == .selection
        let plate = surface == .control
        let message = surface == .incoming || surface == .outgoing
        let s = min(size.width, size.height)
        let rect = CGRect(origin: .zero, size: size).insetBy(dx: 0.42, dy: 0.42)
        let r = max(0, radius - 0.42)
        let outside = outline(rect, radius: r, surface: surface)
        let image = UIGraphicsImageRenderer(size: size).image { renderer in
            let c = renderer.cgContext
            let space = CGColorSpaceCreateDeviceRGB()
            func gradient(_ colors: [UIColor], _ from: CGPoint, _ to: CGPoint, radial: Bool = false) {
                guard let g = CGGradient(colorsSpace: space, colors: colors.map { $0.cgColor } as CFArray, locations: nil) else { return }
                if radial {
                    c.drawRadialGradient(g, startCenter: from, startRadius: 0, endCenter: from, endRadius: max(1, to.x), options: [])
                } else {
                    c.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
                }
            }
            func stroke(_ path: UIBezierPath, _ color: UIColor, _ width: CGFloat) {
                color.setStroke()
                path.lineWidth = width
                path.stroke()
            }
            let start = CGPoint(x: 0, y: 0)
            let end = CGPoint(x: size.width, y: size.height)
            let top = CGPoint(x: 0, y: size.height)
            let silver = Self.color(0xe4eeff)
            c.saveGState()
            outside.addClip()
            if self == .aurora {
                let mint = Self.color(0x34f5c5)
                let blue = Self.color(0x38d9f5)
                let violet = Self.color(0x9b74ff)
                let wide = size.width > 2.4 * size.height
                let palette = wide ? [mint, blue, violet] : [mint, violet, blue, mint]
                if !avatar && surface != .media && surface != .row {
                    let opacity: CGFloat = message ? 0.065 : (lens ? 0.45 : (badge ? 0.30 : 0.19))
                    gradient(palette.map { $0.withAlphaComponent(opacity) }, start, end)
                    let bloom: CGFloat = message ? 0.04 : (lens ? 0.41 : 0.30)
                    let edge = CGPoint(x: max(s * 0.78, size.width * 0.32), y: 0)
                    gradient([mint.withAlphaComponent(bloom), mint.withAlphaComponent(0)], start, edge, radial: true)
                    let tail = wide ? violet : mint
                    gradient([tail.withAlphaComponent(bloom), tail.withAlphaComponent(0)], end, edge, radial: true)
                }
                let line: CGFloat = avatar ? 1.75 : (message ? 0.7 : 1.12)
                for i in 0...3 {
                    c.saveGState()
                    let path = UIBezierPath(roundedRect: rect.insetBy(dx: line/2, dy: line/2), cornerRadius: max(0, r - line/2))
                    c.addPath(path.cgPath)
                    c.setLineWidth(line + CGFloat(i) * (avatar ? 0.65 : 2.15))
                    c.replacePathWithStrokedPath()
                    c.clip()
                    let a: CGFloat = i == 0 ? (message ? 0.43 : 0.86) : 0.085
                    gradient([mint, blue, violet, mint, violet].map { $0.withAlphaComponent(a) }, start, end)
                    c.restoreGState()
                }
                c.restoreGState()
                return
            }
            if !avatar && surface != .media && surface != .row {
                let a: CGFloat = lens ? 0.35 : (message ? 0.065 : 0.15)
                gradient([silver.withAlphaComponent(a), UIColor.white.withAlphaComponent(a * 0.25),
                          UIColor(white: dark ? 0.07 : 0.82, alpha: a * 0.63), silver.withAlphaComponent(a * 0.67)], start, top)
            }
            if lens || surface == .incoming || surface == .row {
                stroke(outside, silver.withAlphaComponent(lens ? 0.61 : 0.28), lens ? 1.8 : 1)
                if lens {
                    gradient([UIColor.white.withAlphaComponent(0.52), UIColor.white.withAlphaComponent(0)], CGPoint(x: r, y: 2), CGPoint(x: s * 0.37, y: 0), radial: true)
                }
                c.restoreGState()
                return
            }
            let depth: CGFloat = avatar ? min(s * 0.085, 3.65) : min(plate ? 9 : 5, s * (badge ? 0.14 : 0.155))
            let flat = badge && rect.width > rect.height * 2
            let a = ring(rect, radius: r, twist: 0, flat: flat)
            let b = ring(rect.insetBy(dx: depth * 0.43, dy: depth * 0.43), radius: max(0,r-depth*0.43), twist: flat ? 0.06 : 0.25, flat: flat)
            let d = ring(rect.insetBy(dx: depth, dy: depth), radius: max(0,r-depth), twist: flat ? 0 : -0.07, flat: flat)
            for i in a.indices {
                let j = (i + 1) % a.count
                let light = CGFloat([0.85,0.22,0.06,0.44,0.16,0.78,0.21,0.35,0.08,0.62,0.13,0.37,0.75,0.12,0.42,0.92][i % 16])
                let gain: CGFloat = (avatar ? 0.91 : (message ? 0.53 : 0.73)) * (abs(a[i].x - a[j].x) > s ? 0.56 : 1)
                let peak = UIColor.white.withAlphaComponent(light * gain)
                let shade = Self.color(0x151825, gain * 0.48)
                let ice = silver.withAlphaComponent(0.11 + 0.24 * light)
                for (points, first, last) in [([a[i],a[j],b[i]],peak,ice), ([a[j],b[j],b[i]],shade,peak),
                                              ([b[i],b[j],d[j]],ice,shade), ([b[i],d[i],d[j]],peak,shade)] {
                    c.saveGState()
                    polygon(points).addClip()
                    gradient([first,last],points[0],points[2])
                    c.restoreGState()
                }
                let line = UIBezierPath()
                line.move(to: a[i])
                line.addLine(to: a[j])
                stroke(line, silver.withAlphaComponent(0.18 + light * 0.80), 1.1)
            }
            stroke(polygon(d), silver.withAlphaComponent(avatar ? 0.68 : 0.31), 0.47)
            if avatar {
                c.setBlendMode(.clear)
                UIBezierPath(ovalIn: rect.insetBy(dx: depth, dy: depth)).fill()
            }
            c.restoreGState()
        }
        Self.tiles.setObject(image, forKey: key, cost: Int(size.width * size.height * image.scale * image.scale * 4))
        return image
    }
}
