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
        if self == .aurora || surface == .selection || surface == .incoming || surface == .outgoing || surface == .row {
            return UIBezierPath(roundedRect: rect, cornerRadius: radius)
        }
        return polygon(ring(rect, radius: radius, twist: 0, flat: surface == .badge && rect.width > 2 * rect.height))
    }

    func texture(_ size: CGSize, radius: CGFloat, surface: VGQuartz.Surface, dark: Bool, tint: UInt32) -> UIImage {
        let key = "\(tint)/\(rawValue)/\(surface.rawValue)/\(size)/\(radius)/\(dark)" as NSString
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
            // A neutral core with a trace of the user's palette in the reflected light.
            let accent = VGQuartz.tint(tint, dark: dark)
            let white = UIColor.white
            let charcoal = Self.color(0x080b13)
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let upper = CGPoint(x: rect.midX, y: rect.minY)
            let lower = CGPoint(x: rect.midX, y: rect.maxY)
            if !avatar && surface != .media && surface != .row {
                let a: CGFloat = lens ? 0.32 : (message ? 0.058 : 0.115)
                gradient([white.withAlphaComponent(a), silver.withAlphaComponent(a * 0.28),
                          charcoal.withAlphaComponent(a * 0.5), accent.withAlphaComponent(a * 0.46)], upper, lower)
                if !message {
                    let reach = CGPoint(x: s * 0.78, y: 0)
                    gradient([white.withAlphaComponent(0.25),white.withAlphaComponent(0)],
                             CGPoint(x: r * 0.62, y: -s*0.22), reach, radial: true)
                }
            }

            // Messages follow the original rounded bubble. No ornaments, pins or rays outside its body.
            if message || lens || surface == .row {
                let alpha: CGFloat = surface == .row ? 0.16 : (surface == .incoming ? 0.36 : 0.70)
                c.saveGState()
                c.addPath(outside.cgPath)
                c.setLineWidth(lens ? 2.8 : (surface == .outgoing ? 2.25 : 1.35))
                c.replacePathWithStrokedPath()
                c.clip()
                gradient([white.withAlphaComponent(alpha),silver.withAlphaComponent(alpha*0.42),
                          accent.withAlphaComponent(alpha*0.23),white.withAlphaComponent(alpha*0.78)],start,end)
                for point in [CGPoint(x:r*0.6,y:1),CGPoint(x:rect.maxX-r*0.6,y:rect.maxY)] {
                    gradient([white.withAlphaComponent(alpha),white.withAlphaComponent(0)],point,
                             CGPoint(x:max(16,r*1.75),y:0),radial:true)
                }
                c.restoreGState()
                if lens {
                    gradient([white.withAlphaComponent(0.38),white.withAlphaComponent(0)], CGPoint(x:r*0.7,y:1), CGPoint(x:s*0.42,y:0), radial:true)
                }
                c.restoreGState()
                return
            }

            // Three continuous cuts. Each facet reflects a strip light according to its own normal.
            let depth: CGFloat = avatar ? min(s * 0.055, 2.55) : min(plate ? 5.5 : 3.2, s * (badge ? 0.11 : 0.087))
            let flat = badge && rect.width > rect.height * 2
            let a = ring(rect, radius: r, twist: 0, flat: flat)
            let b = ring(rect.insetBy(dx: depth * 0.46, dy: depth * 0.46), radius: max(0,r-depth*0.46), twist: flat ? 0.035 : 0.095, flat: flat)
            let d = ring(rect.insetBy(dx: depth, dy: depth), radius: max(0,r-depth), twist: flat ? 0 : -0.04, flat: flat)
            let inside = polygon(d)
            stroke(inside, charcoal.withAlphaComponent(0.38), 1.65)
            for i in a.indices {
                let j = (i+1) % a.count
                let dx = a[j].x-a[i].x, dy = a[j].y-a[i].y
                let distance = hypot(dx,dy)
                guard distance > 0.08 else { continue }
                let nx = dy/distance, ny = -dx/distance
                let dot = min(1,abs(nx * 0.54 + ny * 0.842))
                let glint = pow(dot, 9)
                let light = min(1, 0.12 + 0.81 * glint + 0.13 * abs(sin(CGFloat(i)*1.71)))
                let first = white.withAlphaComponent(light)
                let last = silver.withAlphaComponent(0.055 + 0.27 * light)
                let shade = charcoal.withAlphaComponent(0.46)
                let refraction = accent.withAlphaComponent(0.10 + 0.21 * light)
                func face(_ points: [CGPoint], _ colors: [UIColor], _ p: CGPoint, _ q: CGPoint) {
                    c.saveGState()
                    polygon(points).addClip()
                    gradient(colors,p,q)
                    c.restoreGState()
                }
                face([a[i],a[j],b[j],b[i]], [first,last,refraction], a[i],a[j])
                face([b[i],b[j],d[j],d[i]], [shade,last,first], b[i],b[j])
                face([a[i],b[i],d[j]], [last,white.withAlphaComponent(glint*0.38)], a[i],d[j])
                let edge = UIBezierPath()
                edge.move(to: a[i])
                edge.addLine(to: a[j])
                stroke(edge, white.withAlphaComponent(0.29 + light*0.66), 0.78)
            }
            stroke(inside, silver.withAlphaComponent(avatar ? 0.58 : 0.27), 0.52)
            if avatar {
                c.setBlendMode(.clear)
                UIBezierPath(ovalIn: rect.insetBy(dx: depth,dy: depth)).fill()
            } else if plate {
                // Low-contrast reflection confined to the upper lip, leaving the label clear.
                let lip = UIBezierPath()
                lip.move(to: CGPoint(x:0,y:0))
                lip.addLine(to: CGPoint(x:size.width,y:0))
                lip.addQuadCurve(to: CGPoint(x:0,y:s*0.48),controlPoint:CGPoint(x:center.x*0.95,y:s*0.10))
                lip.close()
                lip.addClip()
                gradient([white.withAlphaComponent(0.11),white.withAlphaComponent(0)], start,center)
            }
            c.restoreGState()
        }
        Self.tiles.setObject(image, forKey: key, cost: Int(size.width * size.height * image.scale * image.scale * 4))
        return image
    }
}
