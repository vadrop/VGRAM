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
    // Older saved profiles can still carry either discontinued finish.
    public static var enabled: Bool { false }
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

    public let layer = CALayer()
    private let delay = Double.random(in: 0 ..< 1)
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
        layer.isHidden = !active || wallpaper || size.width < 9 || size.height < 9 || (radius <= 0 && layer.mask == nil)
        guard !layer.isHidden, let finish = VGMaterial.current else {
            layer.isHidden = true
            layer.contents = nil
            layer.shadowOpacity = 0
            layer.shadowPath = nil
            return
        }
        let compact = min(size.width, size.height)
        let r = min(48, min(compact * 0.5, radius > 0 ? radius : 16))
        let margin: CGFloat = surface == .avatar ? (finish == .crystal ? min(2.35, compact * 0.052) : 1.8) : 0
        if margin > 0 { layer.frame = layer.bounds.insetBy(dx: -margin, dy: -margin) }
        let bounds = layer.bounds
        let cap = ceil(r) + 2
        let tile = CGSize(width: min(ceil(bounds.width), cap * 2 + 196), height: min(ceil(bounds.height), cap * 2 + 70))
        let edge = finish == .aurora && surface == .badge ? min(tile.width, tile.height) / 2 : r + margin
        let image = finish.texture(tile, radius: edge, surface: surface, dark: dark, tint: previewColor ?? VGQuartz.color)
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
            finishLight = finish.illuminate(layer, outline: path, width: finish == .crystal ? min(2.6, compact * 0.062) : 1.0, delay: delay)
        }
        opacity = Float(min(1, VGQuartz.strength * weight))
        layer.opacity = opacity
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
        let material = VGMaterial.current ?? .crystal
        return material.texture(size, radius: radius, surface: .badge, dark: dark, tint: color)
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
