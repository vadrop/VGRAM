import Foundation
import UIKit
import AsyncDisplayKit

// A material layer never participates in hit testing. One decoded mineral texture
// is shared by all surfaces. Only the light position changes while scrolling.
public final class VGQuartz: NSObject {
    public static let changed = Notification.Name("VGRAM.quartz.changed")
    public static var enabled: Bool { (UserDefaults.standard.object(forKey:"vg.quartz") as? Bool) ?? true }
    public static var strength: CGFloat {
        let raw = (UserDefaults.standard.object(forKey:"vg.quartz.power") as? NSNumber)?.doubleValue ?? 0.68
        return CGFloat(min(1,max(0,raw)))
    }
    public static func refresh() { NotificationCenter.default.post(name:changed,object:nil) }
    private static let stone = UIImage(named:"VGQuartzStone.jpg",in:Bundle.main,compatibleWith:nil)?.cgImage
    public let layer = CALayer()
    private let mineral = CALayer()
    private let softLight = CAGradientLayer()
    private let rim = CAGradientLayer()
    private let outline = CAShapeLayer()
    private var dark = false
    private var wallpaper = false
    private var weight:CGFloat = 1
    private var phase:CGFloat = 0.45
    private var lastSize:CGSize = .zero
    private var lastRadius:CGFloat = -1
    private var reduceMotion = false
    private var maskPath:CGPath?
    private var active = true
    public override init() {
        super.init()
        layer.masksToBounds = true
        layer.cornerCurve = .continuous
        mineral.contents = VGQuartz.stone
        mineral.contentsGravity = .resizeAspectFill
        layer.addSublayer(mineral)
        softLight.startPoint = CGPoint(x:0,y:0.23)
        softLight.endPoint = CGPoint(x:1,y:0.77)
        softLight.locations = [0,0.30,0.49,0.52,0.76,1]
        layer.addSublayer(softLight)
        rim.startPoint = CGPoint(x:0,y:0)
        rim.endPoint = CGPoint(x:1,y:0.65)
        rim.colors = [UIColor.white.cgColor,UIColor(white:0.55,alpha:0.23).cgColor,UIColor(white:0.2,alpha:0.36).cgColor,UIColor.white.cgColor]
        outline.lineWidth = 0.8
        outline.strokeColor = UIColor.white.cgColor
        outline.fillColor = nil
        rim.mask = outline
        layer.addSublayer(rim)
        NotificationCenter.default.addObserver(self,selector:#selector(updateStyle),name:VGQuartz.changed,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(updateStyle),name:UIAccessibility.reduceMotionStatusDidChangeNotification,object:nil)
        NotificationCenter.default.addObserver(self,selector:#selector(updateStyle),name:UIAccessibility.reduceTransparencyStatusDidChangeNotification,object:nil)
        updateStyle()
    }
    deinit { NotificationCenter.default.removeObserver(self) }

    @objc private func updateStyle() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        reduceMotion = UIAccessibility.isReduceMotionEnabled
        let p = VGQuartz.strength
        layer.isHidden = !VGQuartz.enabled || !active
        let contrast:CGFloat = UIAccessibility.isReduceTransparencyEnabled ? 0.32 : 1
        let level = weight * contrast * (0.28 + 0.72*p)
        let base:CGFloat = wallpaper ? (dark ? 0.61 : 0.27) : (dark ? 0.29 : 0.16)
        mineral.opacity = Float(base*level)
        rim.opacity = wallpaper ? 0 : Float((dark ? 0.58 : 0.76)*level)
        softLight.opacity = Float(level*(wallpaper ? 0.36 : 1))
        let light = UIColor(white:1,alpha:dark ? 0.16 : 0.50)
        softLight.colors = [UIColor.clear.cgColor,UIColor(white:1,alpha:0.025).cgColor,light.cgColor,UIColor(white:1,alpha:0.055).cgColor,UIColor(white:0,alpha:dark ? 0.08 : 0.045).cgColor,UIColor.clear.cgColor]
        positionLight()
        CATransaction.commit()
    }

    public func attach(_ host:CALayer, size:CGSize, radius:CGFloat, dark:Bool, wallpaper:Bool = false, weight:CGFloat = 1, visible:Bool = true, shape:CGPath? = nil) {
        let fresh = layer.superlayer !== host
        let resized = lastSize != size || lastRadius != radius
        let changed = self.dark != dark || self.weight != weight || self.wallpaper != wallpaper || active != visible
        if !fresh && !resized && !changed && shape == nil && maskPath == nil { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if fresh {
            layer.removeFromSuperlayer()
            host.insertSublayer(layer,at:0)
        }
        self.dark = dark
        self.weight = weight
        self.wallpaper = wallpaper
        self.active = visible
        lastRadius = radius
        lastSize = size
        maskPath = shape
        let rect = CGRect(origin:.zero,size:size)
        layer.frame = rect
        layer.cornerRadius = radius
        if let shape {
            let clipping = (layer.mask as? CAShapeLayer) ?? CAShapeLayer()
            clipping.frame = rect
            clipping.path = shape
            layer.mask = clipping
        } else { layer.mask = nil }
        mineral.frame = rect
        rim.frame = rect
        outline.frame = rect
        outline.path = shape ?? UIBezierPath(roundedRect:rect.insetBy(dx:0.4,dy:0.4),cornerRadius:max(0,radius-0.4)).cgPath
        softLight.bounds = CGRect(x:0,y:0,width:size.width*1.62,height:size.height)
        updateStyle()
        CATransaction.commit()
    }

    private func positionLight() {
        let t:CGFloat = reduceMotion ? 0.42 : phase
        softLight.position = CGPoint(x:lastSize.width*(0.03+0.94*t),y:lastSize.height*0.5)
    }
    public func move(_ value:CGFloat) {
        guard !layer.isHidden, !reduceMotion else { return }
        let next = max(0,min(value,1))
        if abs(next-phase) < 0.001 { return }
        phase = next
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        positionLight()
        CATransaction.commit()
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
                     weight: radius > 0 ? 0.66 : 0.45, visible:tint.cgColor.alpha > 0.01)
    }
    public func setLight(_ fraction:CGFloat) { material?.move(fraction) }
}
