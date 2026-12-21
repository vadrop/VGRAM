import Foundation
import UIKit
import AsyncDisplayKit

// Shared cut-glass artwork. A clear aperture keeps photos and labels intact.
// Rasterise once per cap size and tint, never per scroll position or animation frame.
public final class VGQuartz: NSObject {
    public enum Surface: Int {
        case control, avatar, incoming, outgoing, media, badge, row, selection
    }

    public static let changed = Notification.Name("VGRAM.quartz.changed")
    public static var enabled: Bool { (UserDefaults.standard.object(forKey: "vg.quartz") as? Bool) ?? true }
    public static var strength: CGFloat {
        let raw = (UserDefaults.standard.object(forKey: "vg.quartz.power") as? NSNumber)?.doubleValue ?? 0.96
        return CGFloat(min(1, max(0, raw)))
    }
    public static var color: UInt32 {
        guard let stored = UserDefaults.standard.string(forKey: "vadogram.gradientTheme"),
              let value = UInt32(stored, radix: 16) else { return 0xff808080 }
        return value | 0xff000000
    }

    // Tint the bevel and scattered light from exactly the same hue. Keep
    // silver neutral and give very pale/dark custom colours enough contrast.
    public static func tint(_ color: UInt32, dark: Bool) -> UIColor {
        if color == 0xff808080 { return UIColor(white: dark ? 0.94 : 0.38, alpha: 1) }
        let source = UIColor(red: CGFloat((color >> 16) & 255) / 255, green: CGFloat((color >> 8) & 255) / 255, blue: CGFloat(color & 255) / 255, alpha: 1)
        var hue: CGFloat = 0, sat: CGFloat = 0, value: CGFloat = 0, alpha: CGFloat = 0
        source.getHue(&hue, saturation: &sat, brightness: &value, alpha: &alpha)
        let brightness = dark ? max(0.77, value) : min(0.83, max(0.44, value))
        return UIColor(hue: hue, saturation: min(1, sat * (dark ? 1.12 : 1.30)), brightness: brightness, alpha: 1)
    }
    public static func refresh() {
        NotificationCenter.default.post(name: changed, object: nil)
        NotificationCenter.default.post(name: vgIslandLabelChangedNotification, object: nil)
        NotificationCenter.default.post(name: Notification.Name("vadogram.avatarGlowChanged"), object: nil)
    }

    private final class Artwork: NSObject {
        let base: UIImage
        let light: UIImage
        let vertices: [CGPoint]

        init(base: UIImage, light: UIImage, vertices: [CGPoint]) {
            self.base = base
            self.light = light
            self.vertices = vertices
        }
    }

    private static let cache: NSCache<NSString, Artwork> = {
        let result = NSCache<NSString, Artwork>()
        result.totalCostLimit = 16 * 1024 * 1024
        result.countLimit = 100
        return result
    }()

    public let layer = CALayer()
    private var refraction: CAGradientLayer?
    private var stars: [CAShapeLayer] = []
    private let delay = Double.random(in: 0 ..< 1)
    private static let sweepDuration = 1.28

    // Translate a compact highlight underneath the fixed facet mask.
    // Animating arrays of gradient locations can leave the stops stationary.
    private let lightWindow = CALayer()

    private func updateRefraction(_ art: Artwork, tint: UIColor, quiet: Bool) {
        guard !reduceMotion, !UIAccessibility.isReduceTransparencyEnabled,
              !ProcessInfo.processInfo.isLowPowerModeEnabled,
              !UserDefaults.standard.bool(forKey: "vadogram.extra.staticQuartz"),
              VGQuartz.strength * weight > 0 else {
            clearRefraction()
            return
        }
        let gradient = refraction ?? CAGradientLayer()
        let mask = lightWindow.mask ?? CALayer()
        if refraction == nil {
            refraction = gradient
            lightWindow.mask = mask
            lightWindow.addSublayer(gradient)
            layer.addSublayer(lightWindow)
        }
        lightWindow.frame = layer.bounds
        mask.frame = lightWindow.bounds
        mask.contents = art.light.cgImage
        mask.contentsScale = art.light.scale
        mask.contentsCenter = layer.contentsCenter
        let reverse = surface == .outgoing
        gradient.startPoint = CGPoint(x: reverse ? 1 : 0, y: 0.5)
        gradient.endPoint = CGPoint(x: reverse ? 0 : 1, y: 0.5)
        var hue: CGFloat = 0, sat: CGFloat = 0, value: CGFloat = 0, alpha: CGFloat = 0
        tint.getHue(&hue, saturation: &sat, brightness: &value, alpha: &alpha)
        let neon = UIColor(hue: hue, saturation: min(1, sat * 1.35), brightness: dark ? 1 : 0.88, alpha: 1)
        let ice = UIColor(hue: hue, saturation: sat * 0.34, brightness: 1, alpha: 1)
        let clear = neon.withAlphaComponent(0).cgColor
        gradient.colors = [clear, neon.cgColor, ice.cgColor, tint.withAlphaComponent(0.26).cgColor,
                           neon.cgColor, UIColor.white.cgColor, ice.cgColor, neon.cgColor, clear]
        gradient.locations = [0, 0.20, 0.33, 0.43, 0.53, 0.6667, 0.73, 0.82, 1]
        gradient.opacity = quiet ? 0.58 : 1
        let period = VGQuartz.sweepDuration
        let width = size.width
        let band = CGSize(width: width * 0.48, height: size.height)
        let start = -0.24 * width
        let end = width - start
        if gradient.bounds.size != band || gradient.position.x != (reverse ? end : start) || gradient.animation(forKey: "vg.refraction") == nil {
            gradient.bounds = CGRect(origin: .zero, size: band)
            gradient.position = CGPoint(x: reverse ? end : start, y: size.height * 0.5)
            let wave = CABasicAnimation(keyPath: "position.x")
            wave.fromValue = reverse ? end : start
            wave.toValue = reverse ? start : end
            wave.timingFunction = CAMediaTimingFunction(name: .linear)
            wave.beginTime = 1
            wave.timeOffset = period * delay
            wave.duration = period
            wave.repeatCount = .infinity
            gradient.add(wave, forKey: "vg.refraction")
        }

        // Only the corners of larger cuts sparkle. They share the sweep's
        // parent clock, so resizes and theme changes cannot shift their phase.
        if stars.count != art.vertices.count {
            for star in stars { star.removeFromSuperlayer() }
            stars = art.vertices.map { _ in
                let star = CAShapeLayer()
                let path = UIBezierPath()
                path.move(to: CGPoint(x: 0, y: -6))
                path.addQuadCurve(to: CGPoint(x: 4.6, y: 0), controlPoint: .zero)
                path.addQuadCurve(to: CGPoint(x: 0, y: 6), controlPoint: .zero)
                path.addQuadCurve(to: CGPoint(x: -4.6, y: 0), controlPoint: .zero)
                path.addQuadCurve(to: CGPoint(x: 0, y: -6), controlPoint: .zero)
                path.close()
                star.bounds = CGRect(x: -6, y: -6, width: 12, height: 12)
                star.path = path.cgPath
                star.fillColor = UIColor.white.cgColor
                star.shadowPath = path.cgPath
                star.shadowOpacity = 1
                star.shadowOffset = .zero
                star.shadowRadius = 4.3
                star.opacity = 0
                layer.addSublayer(star)
                return star
            }
        }
        for (index, vertex) in art.vertices.enumerated() {
            let star = stars[index]
            let point = CGPoint(x: vertex.x > art.base.size.width * 0.5 ? size.width - (art.base.size.width - vertex.x) : vertex.x,
                                y: vertex.y > art.base.size.height * 0.5 ? size.height - (art.base.size.height - vertex.y) : vertex.y)
            star.position = point
            star.shadowColor = neon.cgColor
            let x = Double(point.x / size.width)
            let peak = ((reverse ? 1 - x : x) + 0.16) / 1.48
            let flash = CAKeyframeAnimation(keyPath: "opacity")
            flash.values = [0, 0, 1, 0, 0]
            flash.keyTimes = [0, 0.41, 0.5, 0.64, 1]
            let scale = CAKeyframeAnimation(keyPath: "transform.scale")
            scale.keyTimes = flash.keyTimes
            scale.values = [0.12, 0.12, index == 0 ? 1.52 : 1.23, 0.12, 0.12]
            flash.duration = period
            scale.duration = period
            let pulse = CAAnimationGroup()
            pulse.animations = [flash, scale]
            pulse.beginTime = 1
            pulse.duration = period
            pulse.timeOffset = period * (1.5 + delay - peak)
            pulse.repeatCount = .infinity
            star.add(pulse, forKey: "vg.sparkle")
        }
    }

    private func clearRefraction() {
        lightWindow.removeFromSuperlayer()
        lightWindow.mask = nil
        refraction?.removeAllAnimations()
        refraction?.removeFromSuperlayer()
        refraction = nil
        for star in stars { star.removeFromSuperlayer() }
        stars.removeAll()
    }
    private var finishLight: CALayer?
    private var dark = false
    private var wallpaper = false
    private var weight: CGFloat = 1
    private var size: CGSize = .zero
    private var radius: CGFloat = -1
    private var surface: Surface = .control
    private var active = true
    private var phase: CGFloat = 0.5
    private var opacity: Float = 1
    private var reduceMotion = false
    public var previewColor: UInt32? {
        didSet { if oldValue != previewColor { updateStyle() } }
    }

    public override init() {
        super.init()
        layer.contentsGravity = .resize
        layer.masksToBounds = false
        layer.shadowOffset = .zero
        for name in [VGQuartz.changed, Notification.Name.NSProcessInfoPowerStateDidChange, UIAccessibility.reduceMotionStatusDidChangeNotification, UIAccessibility.reduceTransparencyStatusDidChangeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(updateStyle), name: name, object: nil)
        }
    }
    deinit { NotificationCenter.default.removeObserver(self) }

    public func attach(_ host: CALayer, size: CGSize, radius: CGFloat, dark: Bool, wallpaper: Bool = false, weight: CGFloat = 1, visible: Bool = true, shape: CGPath? = nil, surface: Surface = .control) {
        let fresh = layer.superlayer !== host
        if !fresh && self.size == size && self.radius == radius && self.dark == dark && self.weight == weight && self.wallpaper == wallpaper && self.active == visible && self.surface == surface && shape == nil && layer.mask == nil { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if fresh {
            layer.removeFromSuperlayer()
            host.insertSublayer(layer, at: 0)
        }
        self.size = size
        self.radius = radius
        self.dark = dark
        self.weight = weight
        self.wallpaper = wallpaper
        self.active = visible
        self.surface = surface
        layer.frame = CGRect(origin: .zero, size: size)
        if let shape {
            let clip = (layer.mask as? CAShapeLayer) ?? CAShapeLayer()
            clip.frame = layer.bounds
            clip.path = shape
            layer.mask = clip
        } else {
            layer.mask = nil
        }
        updateStyle()
        CATransaction.commit()
    }

    @objc private func updateStyle() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        reduceMotion = UIAccessibility.isReduceMotionEnabled
        finishLight?.removeFromSuperlayer()
        finishLight = nil
        layer.frame = CGRect(origin: layer.frame.origin, size: size)
        if surface == .avatar { layer.frame = CGRect(origin: .zero, size: size) }
        // Leave wallpapers, flat table rows and full-width navigation backdrops alone.
        layer.isHidden = !VGQuartz.enabled || !active || wallpaper || size.width < 9 || size.height < 9 || (radius <= 0 && layer.mask == nil)
        guard !layer.isHidden else { clearRefraction(); layer.contents = nil; return }
        let compact = min(size.width, size.height)
        let r = min(48, min(compact * 0.5, radius > 0 ? radius : 16))
        if let finish = VGMaterial(rawValue: previewColor ?? VGQuartz.color) {
            clearRefraction()
            let margin: CGFloat = surface == .avatar ? (finish == .crystal ? min(3.55, compact * 0.075) : 1.8) : 0
            if margin > 0 { layer.frame = layer.bounds.insetBy(dx: -margin, dy: -margin) }
            let bounds = layer.bounds
            let cap = ceil(r) + 2
            let tile = CGSize(width: min(ceil(bounds.width), cap * 2 + 196), height: min(ceil(bounds.height), cap * 2 + 70))
            let edge = finish == .aurora && surface == .badge ? min(tile.width, tile.height) / 2 : r + margin
            let image = finish.texture(tile, radius: edge, surface: surface, dark: dark)
            layer.contents = image.cgImage
            layer.contentsScale = image.scale
            let x = bounds.width > tile.width ? cap / tile.width : 0
            let y = bounds.height > tile.height ? cap / tile.height : 0
            layer.contentsCenter = CGRect(x: x, y: y, width: 1 - x * 2, height: 1 - y * 2)
            let path = finish.outline(bounds.insetBy(dx: 0.85, dy: 0.85), radius: max(0, edge - 0.85), surface: surface).cgPath
            let reduced = UIAccessibility.isReduceTransparencyEnabled
            let moving = surface == .control || surface == .selection || (surface == .badge && bounds.width > bounds.height * 2.4)
            let glow = !reduced && (moving || (surface == .avatar && finish == .aurora))
            if glow {
                layer.shadowPath = path.copy(strokingWithWidth: 1.3, lineCap: .round, lineJoin: .round, miterLimit: 2)
                layer.shadowColor = (finish == .aurora ? VGMaterial.color(0x54f8d6) : UIColor.white).cgColor
                layer.shadowOpacity = finish == .aurora ? 0.43 : 0.21
                layer.shadowRadius = surface == .avatar ? 2 : 4
            } else {
                layer.shadowPath = nil
                layer.shadowOpacity = 0
            }
            if moving && !reduced && VGMaterial.motion && VGQuartz.strength > 0 {
                finishLight = finish.illuminate(layer, outline: path, width: finish == .crystal ? min(4.6, compact * 0.095) : 1.0, delay: delay)
            }
            opacity = Float(min(1, VGQuartz.strength * weight))
            layer.opacity = opacity
            return
        }
        let cap = ceil(r) + 2
        let tile = CGSize(width: min(ceil(size.width), cap * 2 + 88), height: min(ceil(size.height), cap * 2 + 54))
        let color = previewColor ?? VGQuartz.color
        let key = "\(tile.width)/\(tile.height)/\(r)/\(surface.rawValue)/\(dark)/\(color)" as NSString
        let art: Artwork
        if let cached = VGQuartz.cache.object(forKey: key) {
            art = cached
        } else {
            art = VGQuartz.cut(size: tile, radius: r, surface: surface, dark: dark, color: color)
            VGQuartz.cache.setObject(art, forKey: key, cost: Int(tile.width * tile.height * art.base.scale * art.base.scale * 8))
        }
        layer.contents = art.base.cgImage
        layer.contentsScale = art.base.scale
        let x = size.width > tile.width ? cap / tile.width : 0
        let y = size.height > tile.height ? cap / tile.height : 0
        layer.contentsCenter = CGRect(x: x, y: y, width: 1 - x * 2, height: 1 - y * 2)
        let reduced = UIAccessibility.isReduceTransparencyEnabled
        let quiet = surface == .row
        let mono = color == 0xff808080
        let accent = VGQuartz.tint(color, dark: dark)
        if !quiet && !reduced && layer.mask == nil {
            let path = UIBezierPath(roundedRect: layer.bounds.insetBy(dx: 0.9, dy: 0.9), cornerRadius: max(0, r - 0.9)).cgPath
            layer.shadowPath = path.copy(strokingWithWidth: min(3.0, compact * 0.085), lineCap: .round, lineJoin: .round, miterLimit: 2)
            layer.shadowColor = accent.cgColor
            layer.shadowOpacity = mono ? (dark ? 0.49 : 0.62) : 0.89
            layer.shadowRadius = min(compact * 0.16, mono ? 4.2 : 6.0)
        } else {
            layer.shadowOpacity = 0
            layer.shadowPath = nil
        }
        updateRefraction(art, tint: accent, quiet: quiet)
        let contrast: CGFloat = reduced ? 0.86 : 1
        opacity = Float(min(1, VGQuartz.strength * weight * contrast))
        layer.opacity = reduceMotion ? opacity : opacity * Float(0.93 + 0.07 * sin(phase * .pi))
    }

    public func move(_ value: CGFloat) {
        guard !layer.isHidden, !reduceMotion else { return }
        let next = max(0, min(value, 1))
        guard abs(next - phase) > 0.025 else { return }
        phase = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = opacity * Float(0.93 + 0.07 * sin(next * .pi))
        CATransaction.commit()
    }

    // The Dynamic Island label needs only the static badge artwork, not the animation layers.
    static func badgeImage(size: CGSize, radius: CGFloat, dark: Bool, color: UInt32) -> UIImage {
        return cut(size: size, radius: radius, surface: .badge, dark: dark, color: color).base
    }

    private static func cut(size: CGSize, radius: CGFloat, surface: Surface, dark: Bool, color: UInt32) -> Artwork {
        let w = size.width, h = size.height
        let short = min(w, h)
        let round = abs(w - h) <= 1 && radius > short * 0.44
        let photo = surface == .avatar || surface == .media
        let quiet = surface == .row
        let mono = color == 0xff808080
        let depth = min(radius * 0.62, min(short * (quiet ? 0.053 : 0.14), quiet ? 1.65 : (round ? 5.4 : 5.8)))
        let metal = VGQuartz.tint(color, dark: dark)
        func tone(_ value: CGFloat, _ amount: CGFloat) -> UIColor {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            metal.getRed(&r, green: &g, blue: &b, alpha: &a)
            let t: CGFloat = mono ? amount * 0.08 : amount
            return UIColor(red: value + (r - value) * t, green: value + (g - value) * t, blue: value + (b - value) * t, alpha: 1)
        }
        let ink = tone(0.055, 0.16)
        let silver = tone(0.86, 0.29)
        let frost = tone(1, 0.10)
        let format = UIGraphicsImageRendererFormat()
        format.preferredRange = .standard
        func polygon(_ points: [CGPoint]) -> CGPath {
            let path = CGMutablePath()
            path.addLines(between: points)
            path.closeSubpath()
            return path
        }
        // Distributed reflections. Long straight edges have irregularly spaced
        // junctions, while the crown of a round button has twelve flat cuts.
        func contour(_ fraction: CGFloat, _ twist: CGFloat) -> [CGPoint] {
            let steps = round ? 3 : (surface == .media || (surface == .badge && !round) ? 2 : 4)
            let inset = 0.32 + (depth - 0.32) * fraction
            let rad = max(0.1, radius - inset)
            var result: [CGPoint] = []
            for side in 0 ..< 4 {
                let cx = side == 0 || side == 3 ? w - radius : radius
                let cy = side < 2 ? h - radius : radius
                let horizontal = side % 2 == 0
                let length = (horizontal ? w : h) - 2 * radius
                let count = round || length < 0.5 ? steps : steps + 1
                for i in 0 ..< count {
                    let delta = round || (i != 0 && i != steps) ? twist : 0
                    let angle = (CGFloat(side) + (CGFloat(i) + delta) / CGFloat(steps)) * CGFloat.pi / 2
                    result.append(CGPoint(x: cx + rad * cos(angle), y: cy + rad * sin(angle)))
                }
                if !round && length >= 18, let p = result.last {
                    let stops: [CGFloat] = length > 48 ? [0.13, 0.39, 0.63, 0.90] : [0.35, 0.78]
                    for (index, t) in stops.enumerated() {
                        let skew: CGFloat = index % 2 == 0 ? 0.22 : -0.16
                        let run = length * (t + twist * skew) * (side < 2 ? -1 : 1)
                        result.append(CGPoint(x: p.x + (horizontal ? run : 0), y: p.y + (horizontal ? 0 : run)))
                    }
                }
            }
            return result
        }
        // A stepped bevel, then three terminated quartz prisms at each of
        // two opposing corners. The same vertices drive colour and illumination.
        let outside = contour(0, 0)
        let crown = contour(0.38, 0.13)
        let inside = contour(1, -0.09)
        let outline = polygon(outside)
        let cuts = !quiet && !photo && surface != .badge && radius >= 11 && short >= 30
        let mirror = surface == .outgoing
        let scale = min(1.4, radius / 15.5)
        let origin = max(0, radius * (1 - sqrt(CGFloat(0.5))) - 5 * scale)
        func corner(_ point: CGPoint, _ opposite: Bool) -> CGPoint {
            let x = origin + point.x * scale
            let y = origin + point.y * scale
            return CGPoint(x: opposite != mirror ? w - x : x, y: opposite ? h - y : y)
        }
        let vertices = cuts ? [false, true].map { corner(CGPoint(x: 4.4, y: 4.6), $0) } : []
        // Each column has a short cap, two shoulders, a ridge and a cut foot.
        let prisms: [[CGPoint]] = [
            [CGPoint(x: 0.8,y: 8.3), CGPoint(x: 1.9,y: 11.1), CGPoint(x: 3.4,y: 7.5),
             CGPoint(x: 3.2,y: 9.6), CGPoint(x: 6.1,y: 12.7), CGPoint(x: 7.4,y: 11.6), CGPoint(x: 7.7,y: 9.4)],
            [CGPoint(x: 9.5,y: 0.7), CGPoint(x: 7.6,y: 3.5), CGPoint(x: 11.7,y: 2.4),
             CGPoint(x: 9.9,y: 3.4), CGPoint(x: 8.6,y: 7.5), CGPoint(x: 11.1,y: 7.7), CGPoint(x: 13.1,y: 6.1)],
            [CGPoint(x: 1.2,y: 1.1), CGPoint(x: 1.6,y: 5.8), CGPoint(x: 5.8,y: 1.5),
             CGPoint(x: 4.4,y: 4.6), CGPoint(x: 6.7,y: 10.6), CGPoint(x: 9.5,y: 9.1), CGPoint(x: 10.6,y: 6.4)]
        ]
        let light: [CGFloat] = [0.12,0.47,0.92,0.41,0.18,0.36,0.58,0.98,0.51,0.16,0.27,0.69,0.22,0.48,0.19,0.84,0.62,0.28,0.14,0.44,0.78,0.34,0.12]
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        func render(_ illumination: Bool) -> UIImage {
            return renderer.image { context in
                let c = context.cgContext
                c.setLineJoin(.round)
                func fill(_ points: [CGPoint], _ color: UIColor, _ alpha: CGFloat) {
                    c.addPath(polygon(points))
                    c.setFillColor(color.withAlphaComponent(alpha).cgColor)
                    c.fillPath()
                }
                func line(_ points: [CGPoint], _ color: UIColor, _ alpha: CGFloat, _ width: CGFloat) {
                    c.beginPath()
                    c.addLines(between: points)
                    c.setLineWidth(width)
                    c.setStrokeColor(color.withAlphaComponent(alpha).cgColor)
                    c.strokePath()
                }
                let space = CGColorSpaceCreateDeviceRGB()
                func sheen(_ points: [CGPoint], _ a: UIColor, _ b: UIColor, _ start: CGPoint, _ end: CGPoint) {
                    guard let gradient = CGGradient(colorsSpace: space, colors: [a.cgColor, b.cgColor] as CFArray, locations: [0, 1]) else { return }
                    c.saveGState()
                    c.addPath(polygon(points))
                    c.clip()
                    c.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                    c.restoreGState()
                }
                c.saveGState()
                c.addPath(outline)
                c.addPath(polygon(inside))
                c.clip(using: .evenOdd)
                if !illumination {
                    c.setFillColor(ink.withAlphaComponent(quiet ? 0.36 : (dark ? 0.76 : 0.85)).cgColor)
                    c.fill(CGRect(origin: .zero, size: size))
                }
                let gain: CGFloat = quiet ? 0.55 : 1
                for i in outside.indices {
                    let j = (i + 1) % outside.count
                    let l = light[i % light.count]
                    let k = light[(i + 5) % light.count]
                    let a = outside[i], b = outside[j], m = crown[i], n = crown[j], u = inside[i], v = inside[j]
                    if illumination {
                        // Alternate bright and dark faces so a moving highlight
                        // refracts at each junction instead of washing out the cut.
                        fill([a,b,n,m], .white, 0.51 + l * 0.47)
                        fill([m,n,v,u], .white, 0.25 + k * 0.68)
                        line([a,m,n,v], .white, 0.94, 0.78)
                        line([u,v], .white, 0.62, 0.60)
                    } else {
                        let bevel = i % 3 == 0 ? metal : silver
                        sheen([a,b,n,m], frost.withAlphaComponent(gain * (0.26 + 0.74 * l)),
                              bevel.withAlphaComponent(gain * k), a, b)
                        sheen([m,n,v,u], metal.withAlphaComponent(gain * (0.16 + 0.69 * k)),
                              ink.withAlphaComponent(0.25 + 0.55 * l), m, v)
                        line([a,b], dark ? silver : ink, 0.45 + 0.51 * l, 0.94)
                        line([u,v], dark ? frost : ink, gain * (0.27 + 0.50 * k), 0.55)
                        if !quiet {
                            line([a,m,n], frost, 0.23 + 0.69 * l, 0.55)
                            line([m,u], silver, 0.32 + 0.46 * k, 0.39)
                        }
                    }
                }
                c.restoreGState()
                guard cuts else { return }
                for opposite in [false, true] {
                    for prism in prisms {
                        let p = prism.map { corner($0, opposite) }
                        let left = [p[1],p[3],p[5],p[4]]
                        let right = [p[3],p[2],p[6],p[5]]
                        let cap = [p[0],p[2],p[3],p[1]]
                        let edges = [p[0],p[1],p[4],p[5],p[6],p[2],p[0]]
                        if illumination {
                            c.addPath(polygon(edges))
                            c.setBlendMode(.clear)
                            c.fillPath()
                            c.setBlendMode(.normal)
                            fill(left, .white, 0.28)
                            fill(right, .white, 0.79)
                            fill(cap, .white, 0.65)
                        } else {
                            fill(edges, ink, 0.92)
                            sheen(left, metal, ink, p[1], p[5])
                            sheen(right, frost, metal, p[3], p[6])
                            fill(cap, silver, 0.92)
                            fill([p[0],p[3],p[1]], metal, 0.88)
                            line(edges, dark ? frost : ink, 0.83, 0.48)
                        }
                        line([p[0],p[3],p[5]], .white, 0.96, 0.56)
                        line([p[1],p[3],p[2]], .white, 0.82, 0.44)
                    }
                }
            }
        }
        return Artwork(base: render(false), light: render(true), vertices: vertices)
    }

}

// Used by conventional UIKit lists outside the node-based settings screens.
public final class VGQuartzBackdrop: UIView {
    public let finish = VGQuartz()
    public var dark = true { didSet { setNeedsLayout() } }
    public override init(frame:CGRect) {
        super.init(frame:frame)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        autoresizingMask = [.flexibleWidth,.flexibleHeight]
    }
    public required init?(coder:NSCoder) { fatalError() }
    public override func layoutSubviews() {
        super.layoutSubviews()
        finish.attach(layer,size:bounds.size,radius:0,dark:dark,wallpaper:true)
    }
    public func scroll(_ offset:CGFloat) {
        finish.move(0.5+0.5*sin(offset*0.005))
    }
}

// Keep the existing row's clipping, highlight, swipe controls and accessibility.
// ASDisplayNode may be initialised off-main. Only its loaded layer owns the texture.
public final class VGQuartzListSurface: ASDisplayNode {
    private var material: VGQuartz?
    public override init() {
        super.init()
    }
    public override func didLoad() {
        super.didLoad()
        self.setNeedsLayout()
    }
    public override func layout() {
        super.layout()
        guard self.isNodeLoaded, self.bounds.width > 1, self.bounds.height > 1 else { return }
        let stone = material ?? VGQuartz()
        material = stone
        let tint = self.backgroundColor ?? UIColor.clear
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, alpha: CGFloat = 1
        let resolved = tint.getRed(&r, green:&g, blue:&b, alpha:&alpha)
        let dark = resolved ? (r*0.21 + g*0.72 + b*0.07 < 0.5) : false
        let radius = min(self.layer.cornerRadius, min(bounds.width, bounds.height)*0.5)
        stone.attach(self.layer, size:self.bounds.size, radius:radius, dark:dark,
                     weight: radius > 0 ? 0.66 : 0.45, visible:tint.cgColor.alpha > 0.01, surface:.row)
    }
    public func setLight(_ fraction:CGFloat) { material?.move(fraction) }
}
