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

    private static let cache: NSCache<NSString, UIImage> = {
        let result = NSCache<NSString, UIImage>()
        result.totalCostLimit = 10 * 1024 * 1024
        result.countLimit = 100
        return result
    }()
    public let layer = CALayer()
    private let tips = CAShapeLayer()
    private var refraction: CAGradientLayer?
    private var rim: CAShapeLayer?
    private let delay = Double.random(in: 0.0 ... 3.2)

    // A one-point band follows the bezel. The centre, labels and images never receive a tint.
    private func updateRefraction(radius: CGFloat, tint: UIColor, quiet: Bool) {
        guard !reduceMotion, !UIAccessibility.isReduceTransparencyEnabled,
              !ProcessInfo.processInfo.isLowPowerModeEnabled,
              !UserDefaults.standard.bool(forKey: "vadogram.extra.staticQuartz"),
              layer.mask == nil, size.width * size.height < 155000 else {
            clearRefraction()
            return
        }
        let gradient = refraction ?? CAGradientLayer()
        let outline = rim ?? CAShapeLayer()
        if refraction == nil {
            refraction = gradient
            rim = outline
            gradient.mask = outline
            layer.addSublayer(gradient)
            outline.fillColor = nil
            outline.strokeColor = UIColor.white.cgColor
            gradient.startPoint = CGPoint(x: 0.0, y: 0.25)
            gradient.endPoint = CGPoint(x: 1.0, y: 0.75)
        }
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        tint.getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let prism = UIColor(hue: (h + 0.095).truncatingRemainder(dividingBy: 1), saturation: s * 0.82, brightness: dark ? 1 : 0.84, alpha: 1)
        let clear = tint.withAlphaComponent(0).cgColor
        gradient.colors = [clear, tint.cgColor, UIColor.white.cgColor, prism.cgColor, clear]
        gradient.opacity = quiet ? 0.51 : 0.95
        gradient.frame = layer.bounds
        outline.frame = gradient.bounds
        outline.lineWidth = quiet ? 1.0 : 1.55
        outline.path = UIBezierPath(roundedRect: outline.bounds.insetBy(dx: 0.85, dy: 0.85), cornerRadius: max(0, radius - 0.85)).cgPath
        if gradient.animation(forKey: "vg.refraction") == nil {
            let shine = CABasicAnimation(keyPath: "locations")
            shine.fromValue = [-0.70, -0.46, -0.35, -0.27, 0.0]
            shine.toValue = [1.0, 1.24, 1.35, 1.43, 1.7]
            shine.duration = 4.8 + delay
            shine.timeOffset = delay
            shine.repeatCount = .infinity
            shine.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            gradient.add(shine, forKey: "vg.refraction")
        }
        if layer.shadowOpacity > 0, layer.animation(forKey: "vg.glow") == nil {
            let pulse = CABasicAnimation(keyPath: "shadowOpacity")
            pulse.fromValue = layer.shadowOpacity * 0.44
            pulse.toValue = layer.shadowOpacity
            pulse.duration = 2.4 + delay * 0.5
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            layer.add(pulse, forKey: "vg.glow")
        } else if layer.shadowOpacity == 0 {
            layer.removeAnimation(forKey: "vg.glow")
        }
    }

    private func clearRefraction() {
        refraction?.removeAllAnimations()
        refraction?.removeFromSuperlayer()
        refraction = nil
        rim = nil
        layer.removeAnimation(forKey: "vg.glow")
    }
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
        // Leave wallpapers, flat table rows and full-width navigation backdrops alone.
        layer.isHidden = !VGQuartz.enabled || !active || wallpaper || size.width < 9 || size.height < 9 || (radius <= 0 && layer.mask == nil)
        guard !layer.isHidden else { clearRefraction(); layer.contents = nil; return }
        let compact = min(size.width, size.height)
        let r = min(48, min(compact * 0.5, radius > 0 ? radius : 16))
        let cap = ceil(r) + 2
        let tile = CGSize(width: min(ceil(size.width), cap * 2 + 88), height: min(ceil(size.height), cap * 2 + 54))
        let color = previewColor ?? VGQuartz.color
        let key = "\(tile.width)/\(tile.height)/\(r)/\(surface.rawValue)/\(dark)/\(color)" as NSString
        let image: UIImage
        if let cached = VGQuartz.cache.object(forKey: key) {
            image = cached
        } else {
            image = VGQuartz.cut(size: tile, radius: r, surface: surface, dark: dark, color: color)
            VGQuartz.cache.setObject(image, forKey: key, cost: Int(tile.width * tile.height * image.scale * image.scale * 4))
        }
        layer.contents = image.cgImage
        layer.contentsScale = image.scale
        let x = size.width > tile.width ? cap / tile.width : 0
        let y = size.height > tile.height ? cap / tile.height : 0
        layer.contentsCenter = CGRect(x: x, y: y, width: 1 - x * 2, height: 1 - y * 2)
        // Explicit stroked path keeps the glow off the centre of a photo, avoids
        // alpha sampling on scroll and is independent of the nine-slice texture.
        let reduced = UIAccessibility.isReduceTransparencyEnabled
        let quiet = surface == .row
        let mono = color == 0xff808080
        if !quiet && !reduced && layer.mask == nil {
            // Two opposed facets cross the silhouette. Keep the area between
            // neighbouring messages clear, even at the smallest line height.
            let bubble = surface == .incoming || surface == .outgoing
            let reach: CGFloat = bubble ? 1.65 : min(2.4, compact * 0.07)
            let width: CGFloat = min(r * 0.51, 7.0)
            let facets = UIBezierPath()
            for flip in [false, true] {
                func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                    let px = r + x
                    return flip ? CGPoint(x: size.width - px, y: size.height - y) : CGPoint(x: px, y: y)
                }
                facets.move(to: point(-width, width * 0.37))
                facets.addLine(to: point(-width * 0.13, -reach))
                facets.addLine(to: point(width * 1.45, 0.8))
                facets.addLine(to: point(width * 0.3, 2.5))
                facets.close()
                facets.move(to: point(-width * 0.13, -reach))
                facets.addLine(to: point(width * 0.3, 2.5))
            }
            if tips.superlayer == nil { layer.addSublayer(tips) }
            tips.frame = layer.bounds
            tips.path = facets.cgPath
            tips.fillColor = VGQuartz.tint(color, dark: dark).withAlphaComponent(0.68).cgColor
            tips.strokeColor = UIColor.white.withAlphaComponent(0.91).cgColor
            tips.lineWidth = 0.52
            tips.lineJoin = .bevel
            let path = UIBezierPath(roundedRect: layer.bounds.insetBy(dx: 0.9, dy: 0.9), cornerRadius: max(0, r - 0.9)).cgPath
            layer.shadowPath = path.copy(strokingWithWidth: min(3.0, compact * 0.085), lineCap: .round, lineJoin: .round, miterLimit: 2)
            layer.shadowColor = VGQuartz.tint(color, dark: dark).cgColor
            layer.shadowOpacity = mono ? (dark ? 0.55 : 0.72) : 0.94
            layer.shadowRadius = min(compact * 0.16, mono ? 4.2 : 6.0)
        } else {
            tips.removeFromSuperlayer()
            layer.shadowOpacity = 0
            layer.shadowPath = nil
        }
        updateRefraction(radius: r, tint: VGQuartz.tint(color, dark: dark), quiet: quiet)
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

    static func cut(size: CGSize, radius: CGFloat, surface: Surface, dark: Bool, color: UInt32) -> UIImage {
        let w = size.width, h = size.height
        let short = min(w, h)
        let round = abs(w - h) <= 1 && radius > short * 0.44
        let photo = surface == .avatar || surface == .media
        let quiet = surface == .row
        let selection = surface == .selection
        let mono = color == 0xff808080
        let depth = min(radius * 0.64, min(short * (quiet ? 0.053 : 0.132), quiet ? 1.65 : (round ? 5.4 : 5.9)))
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
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let c = renderer.cgContext
            func polygon(_ points: [CGPoint]) -> CGPath {
                let path = CGMutablePath()
                path.addLines(between: points)
                path.closeSubpath()
                return path
            }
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
            let outside = contour(0, 0)
            let crown = contour(0.41, 0.38)
            let inside = contour(1, -0.14)
            let outline = polygon(outside)
            c.addPath(outline)
            c.clip()
            // Under the rim, dark silver separates white reflections from light
            // glass. The open centre of a photo is never covered by a wash.
            if !photo {
                let a = dark ? silver : ink
                let strength: CGFloat = quiet ? 0.065 : (selection ? 0.24 : 0.135)
                sheen(outside, a.withAlphaComponent(strength), a.withAlphaComponent(0.012), CGPoint(x: w * 0.3, y: 0), CGPoint(x: w * 0.42, y: h * 0.78))
                if !quiet && !selection && surface != .outgoing && surface != .incoming {
                    let left = CGPoint(x: 0, y: h * 0.61)
                    let right = CGPoint(x: w, y: h * 0.28)
                    let upper = CGPoint(x: w * 0.21, y: 0)
                    let lower = CGPoint(x: w * 0.77, y: h)
                    sheen([left, upper, CGPoint(x: w * 0.80, y: 0)], frost.withAlphaComponent(dark ? 0.23 : 0.68), silver.withAlphaComponent(0), upper, CGPoint(x: w * 0.43, y: h * 0.33))
                    sheen([right, lower, CGPoint(x: w * 0.17, y: h)], metal.withAlphaComponent(mono ? 0.15 : 0.3), ink.withAlphaComponent(0), lower, CGPoint(x: w * 0.56, y: h * 0.63))
                }
            }
            c.addPath(outline)
            c.addPath(polygon(inside))
            c.setFillColor(ink.withAlphaComponent(quiet ? 0.44 : (dark ? 0.72 : 0.84)).cgColor)
            c.drawPath(using: .eoFill)
            let light: [CGFloat] = [0.12,0.47,0.92,0.41,0.18,0.36,0.58,0.98,0.51,0.16,0.27,0.69,0.22,0.48,0.19,0.84,0.62,0.28,0.14,0.44,0.78,0.34,0.12]
            c.setLineJoin(.round)
            let gain: CGFloat = quiet ? 0.55 : 1.0
            for i in outside.indices {
                let j = (i + 1) % outside.count
                let l = light[i % light.count]
                let k = light[(i + 5) % light.count]
                let a = outside[i], b = outside[j], m = crown[i], n = crown[j], u = inside[i], v = inside[j]
                fill([a,b,m], frost, gain * l * 0.86)
                fill([b,n,m], i % 3 == 0 ? metal : silver, gain * k * 0.85)
                fill([m,n,v], ink, 0.72 * l)
                fill([u,m,v], i % 3 == 1 ? metal : silver, gain * (0.12 + 0.66 * k))
                if !quiet && (l > 0.53 || k > 0.71) {
                    sheen([a,m,v], frost.withAlphaComponent(0.92), metal.withAlphaComponent(0.05), a, v)
                    line([a,m,v], frost, 0.60 * k, 0.34)
                }
                line([a,b], dark ? silver : ink, 0.43 + 0.54 * l, 1.02)
                line([u,v], dark ? frost : ink, gain * (0.27 + 0.50 * k), 0.49)
                if !quiet { line([m,n], frost, 0.18 + 0.66 * l, 0.41) }
            }
            // Two concentrated caustics and weaker opposite tints, anchored to
            // actual vertices. Leave the picture and label aperture transparent.
            if !quiet {
                c.addPath(outline)
                c.addPath(polygon(inside))
                c.clip(using: .evenOdd)
                for corner in 0 ..< 4 {
                    let bright = corner == 0 || corner == 2
                    let anchor = CGPoint(x: corner == 0 || corner == 3 ? w : 0, y: corner < 2 ? h : 0)
                    func distance(_ p: CGPoint) -> CGFloat { return hypot(p.x - anchor.x, p.y - anchor.y) }
                    guard let i = crown.indices.min(by: { distance(crown[$0]) < distance(crown[$1]) }) else { continue }
                    let p = crown[i]
                    let j = (i + 1) % crown.count
                    let k = (i + crown.count - 1) % crown.count
                    let hot = bright ? UIColor.white : metal
                    let colors = [hot.withAlphaComponent(bright ? 1 : 0.65).cgColor, metal.withAlphaComponent(mono ? 0.34 : 0.76).cgColor, metal.withAlphaComponent(0).cgColor]
                    if let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 0.29, 1]) {
                        c.drawRadialGradient(gradient, startCenter: p, startRadius: 0, endCenter: p, endRadius: min(short * 0.48, 17), options: [])
                    }
                    if bright {
                        fill([outside[k], p, inside[j]], frost, 0.54)
                        line([crown[k], p, outside[j]], .white, 0.94, 0.75)
                    }
                }
            }
        }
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
