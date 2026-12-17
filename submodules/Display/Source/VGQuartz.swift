import Foundation
import UIKit
import AsyncDisplayKit

// Shared cut-glass artwork. A clear aperture keeps photos and labels intact.
// Rasterise once per cap size and tint, never per scroll position or animation frame.
public final class VGQuartz: NSObject {
    public enum Surface: Int {
        case control, avatar, incoming, outgoing, media, badge, row
    }

    public static let changed = Notification.Name("VGRAM.quartz.changed")
    public static var enabled: Bool { (UserDefaults.standard.object(forKey: "vg.quartz") as? Bool) ?? true }
    public static var strength: CGFloat {
        let raw = (UserDefaults.standard.object(forKey: "vg.quartz.power") as? NSNumber)?.doubleValue ?? 0.82
        return CGFloat(min(1, max(0, raw)))
    }
    public static var color: UInt32 {
        guard UserDefaults.standard.bool(forKey: "vg.quartz.custom"),
              let stored = UserDefaults.standard.string(forKey: "vadogram.gradientTheme"),
              let value = UInt32(stored, radix: 16) else { return 0xff808080 }
        return value
    }
    public static func refresh() {
        NotificationCenter.default.post(name: changed, object: nil)
        NotificationCenter.default.post(name: Notification.Name("vadogram.avatarGlowChanged"), object: nil)
    }

    private static let cache: NSCache<NSString, UIImage> = {
        let result = NSCache<NSString, UIImage>()
        result.totalCostLimit = 10 * 1024 * 1024
        result.countLimit = 100
        return result
    }()
    public let layer = CALayer()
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
        layer.masksToBounds = true
        for name in [VGQuartz.changed, UIAccessibility.reduceMotionStatusDidChangeNotification, UIAccessibility.reduceTransparencyStatusDidChangeNotification] {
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
        guard !layer.isHidden else { layer.contents = nil; return }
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
        let contrast: CGFloat = UIAccessibility.isReduceTransparencyEnabled ? 0.44 : 1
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

    private static func cut(size: CGSize, radius: CGFloat, surface: Surface, dark: Bool, color: UInt32) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.preferredRange = .standard
        let w = size.width, h = size.height
        let isRound = abs(w - h) <= 1 && radius >= min(w, h) * 0.45
        let subtle = surface == .incoming || surface == .row
        let clearCenter = surface == .avatar || surface == .media
        let mono = color == 0xff808080
        let red = CGFloat((color >> 16) & 255) / 255
        let green = CGFloat((color >> 8) & 255) / 255
        let blue = CGFloat(color & 255) / 255
        let accent = mono ? UIColor.white : UIColor(red: red, green: green, blue: blue, alpha: 1)
        let ice = UIColor(red: 0.66 + red * 0.34, green: 0.66 + green * 0.34, blue: 0.66 + blue * 0.34, alpha: 1)
        let depth = min(min(w, h) * 0.12, min(radius * 0.52, isRound ? 5.2 : 4.4))
        let edge: CGFloat = subtle ? 0.95 : depth
        let center = CGPoint(x: w * 0.5, y: h * 0.5)
        // Offset adjacent cuts so that the bevel breaks up into triangular planes.
        func ring(_ inset: CGFloat, _ twist: CGFloat) -> [CGPoint] {
            var points: [CGPoint] = []
            let steps = isRound ? 3 : 4
            for corner in 0 ..< 4 {
                let cx = corner == 0 || corner == 3 ? w - radius : radius
                let cy = corner < 2 ? h - radius : radius
                for j in 0 ... steps {
                    if isRound && j == steps { continue }
                    let delta = isRound || (j > 0 && j < steps) ? twist : 0
                    let angle = (CGFloat(corner) + (CGFloat(j) + delta) / CGFloat(steps)) * CGFloat.pi * 0.5
                    let distance = max(0, radius - inset)
                    points.append(CGPoint(x: cx + distance * cos(angle), y: cy + distance * sin(angle)))
                }
                // Split long, straight bands into alternating, offset prism cuts.
                let horizontal = corner % 2 == 0
                let span = (horizontal ? w : h) - 2 * radius
                if !isRound && span > 14, let p = points.last {
                    let count = min(6, Int(ceil(span / 22)))
                    let direction: CGFloat = corner < 2 ? -1 : 1
                    for part in 1 ..< max(1, count) {
                        let skew: CGFloat = part % 2 == 0 ? -0.65 : 1
                        let offset = direction * span * (CGFloat(part) + skew * twist) / CGFloat(count)
                        points.append(CGPoint(x: p.x + (horizontal ? offset : 0), y: p.y + (horizontal ? 0 : offset)))
                    }
                }
            }
            return points
        }
        let outer = ring(0.38, 0)
        let ridge = ring(edge * 0.56, 0.43)
        let inner = ring(edge, -0.15)
        return UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let c = renderer.cgContext
            func path(_ points: [CGPoint]) {
                c.beginPath()
                c.addLines(between: points)
                c.closePath()
            }
            func face(_ a: CGPoint, _ b: CGPoint, _ d: CGPoint, _ tint: UIColor, _ strength: CGFloat) {
                path([a,b,d])
                c.setFillColor(tint.withAlphaComponent(strength).cgColor)
                c.fillPath()
            }
            path(outer)
            c.clip()
            if !clearCenter {
                let shade = dark ? UIColor.white : UIColor.black
                let amount: CGFloat = subtle ? 0.045 : 0.105
                let colors = [shade.withAlphaComponent(amount * 1.55).cgColor, shade.withAlphaComponent(amount * 0.28).cgColor, accent.withAlphaComponent(amount).cgColor]
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0,0.56,1]) {
                    c.drawLinearGradient(gradient, start: CGPoint(x: w * 0.32, y: 0), end: CGPoint(x: w * 0.47, y: h), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
                if !subtle && surface == .control {
                    face(CGPoint(x: 0, y: h * 0.48), CGPoint(x: w * 0.68, y: 0), CGPoint(x: w * 0.31, y: 0), .white, 0.095)
                    face(CGPoint(x: w, y: h * 0.42), CGPoint(x: w * 0.21, y: h), CGPoint(x: w * 0.78, y: h), accent, 0.085)
                }
            }
            let lights: [CGFloat] = [0.13,0.74,0.35,0.97,0.26,0.57,0.18,0.38,0.92,0.54,0.16,0.81,0.32,0.66,0.19,0.45,0.95,0.24,0.41,0.22]
            for i in outer.indices {
                let j = (i + 1) % outer.count
                let light = lights[i % lights.count]
                let reflected = lights[(i + 7) % lights.count]
                let hue = (i % 3 == 0 || i % 5 == 1) ? accent : ice
                let k: CGFloat = subtle ? 0.49 : 1
                face(outer[i], outer[j], ridge[i], .white, k * light)
                face(ridge[i], outer[j], ridge[j], hue, k * reflected * 0.84)
                face(ridge[i], ridge[j], inner[j], .black, k * light * 0.59)
                face(inner[i], ridge[i], inner[j], hue, k * reflected * 0.69)
            }
            path(outer)
            c.setLineWidth(0.98)
            c.setStrokeColor(ice.withAlphaComponent(subtle ? 0.35 : 0.76).cgColor)
            c.strokePath()
            path(inner)
            c.setLineWidth(0.42)
            c.setStrokeColor(ice.withAlphaComponent(subtle ? 0.12 : 0.52).cgColor)
            c.strokePath()
            if !subtle {
                // Opposing highlights stay on the bevel, even on extra wide capsules.
                for side in [false, true] {
                    let target = side ? CGPoint(x: w, y: h) : CGPoint.zero
                    func distance(_ p: CGPoint) -> CGFloat { return hypot(p.x - target.x, p.y - target.y) }
                    guard let index = ridge.indices.min(by: { distance(ridge[$0]) < distance(ridge[$1]) }) else { continue }
                    let p = ridge[index]
                    let j = (index + 1) % ridge.count
                    let k = (index + ridge.count - 1) % ridge.count
                    face(ridge[k], outer[index], inner[j], ice, 0.34)
                    face(outer[k], ridge[index], ridge[j], .white, 0.55)
                    if !clearCenter {
                        let tip = CGPoint(x: p.x + (center.x - p.x) * 0.42, y: p.y + (center.y - p.y) * 0.42)
                        face(ridge[k], ridge[index], tip, .white, 0.16)
                        face(ridge[index], inner[j], tip, accent, 0.09)
                    }
                    let glint = [UIColor.white.withAlphaComponent(0.91).cgColor, accent.withAlphaComponent(mono ? 0.22 : 0.53).cgColor, accent.withAlphaComponent(0).cgColor]
                    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: glint as CFArray, locations: [0,0.26,1]) {
                        c.drawRadialGradient(gradient, startCenter: p, startRadius: 0, endCenter: p, endRadius: min(11, center.y * 0.56), options: [])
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
