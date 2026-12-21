import UIKit

/// A cached sky and two independent bands. No display link, per-frame drawing or row snapshots.
public final class VGWorldView: UIView {
    private let sky = CALayer()
    private let curtains = [CALayer(), CALayer()]
    private var active = true
    public var material: VGMaterial? {
        didSet { if oldValue != material { rebuild() } }
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        isOpaque = false
        layer.addSublayer(sky)
        for curtain in curtains { layer.addSublayer(curtain) }
        let center = NotificationCenter.default
        for name in [UIAccessibility.reduceMotionStatusDidChangeNotification, UIAccessibility.reduceTransparencyStatusDidChangeNotification, Notification.Name.NSProcessInfoPowerStateDidChange, VGQuartz.changed] {
            center.addObserver(self, selector: #selector(rebuild), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(stop), name: UIApplication.willResignActiveNotification, object: nil)
        center.addObserver(self, selector: #selector(start), name: UIApplication.didBecomeActiveNotification, object: nil)
    }

    public required init?(coder: NSCoder) { fatalError() }
    deinit { NotificationCenter.default.removeObserver(self) }
    @objc private func stop() { active = false; sync() }
    @objc private func start() { active = true; sync() }
    public override func didMoveToWindow() {
        super.didMoveToWindow()
        sync()
    }

    private func sync() {
        VGMaterial.observeTilt(in: self, visible: active && window != nil && material == .crystal)
        for curtain in curtains { VGMaterial.pause(curtain, !active || window == nil) }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        sky.frame = bounds
        for curtain in curtains {
            curtain.bounds = CGRect(x: 0, y: 0, width: bounds.width * 1.24, height: bounds.height)
            curtain.position = CGPoint(x: bounds.midX, y: bounds.midY)
        }
        CATransaction.commit()
    }

    @objc private func rebuild() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        defer { sync() }
        isHidden = material == nil
        for curtain in curtains {
            curtain.removeAllAnimations()
            curtain.contents = nil
        }
        guard let material else { sky.contents = nil; return }
        sky.contents = material == .crystal ? Self.stone.cgImage : Self.night.cgImage
        guard material == .aurora else { return }
        for (i, curtain) in curtains.enumerated() {
            curtain.contents = Self.bands[i].cgImage
            let strength: Float = UIAccessibility.isReduceTransparencyEnabled ? 0.37 : 0.97
            curtain.opacity = strength
            guard VGMaterial.motion, !UIAccessibility.isReduceTransparencyEnabled else { continue }
            let direction: CGFloat = i == 0 ? 1 : -1
            let duration = i == 0 ? 9.0 : 13.0
            let drift = CABasicAnimation(keyPath: "transform")
            drift.fromValue = CATransform3DMakeTranslation(-20 * direction, 7 * direction, 0)
            var target = CATransform3DMakeScale(1.05, 1.075, 1)
            target.m21 = direction * 0.036
            target.m41 = direction * 17
            target.m42 = -direction * 11
            drift.toValue = target
            drift.duration = duration
            drift.autoreverses = true
            drift.repeatCount = .infinity
            drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            drift.beginTime = 1
            curtain.add(drift, forKey: "vg.drift")
            let breath = CABasicAnimation(keyPath: "opacity")
            breath.fromValue = strength * 0.72
            breath.toValue = strength
            breath.duration = i == 0 ? 5 : 8
            breath.autoreverses = true
            breath.repeatCount = .infinity
            breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breath.beginTime = 1
            curtain.add(breath, forKey: "vg.breathe")
        }
        sync()
    }

    private static let stone = backdrop(aurora: false)
    private static let night = backdrop(aurora: true)
    private static let bands = [band(0), band(1)]

    private static func paint(_ draw: (CGContext) -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: CGSize(width: 540, height: 1100), format: format).image { draw($0.cgContext) }
    }

    private static func backdrop(aurora: Bool) -> UIImage {
        paint { c in
            var seed: UInt32 = 173
            func noise() -> CGFloat {
                seed = seed &* 1664525 &+ 1013904223
                return CGFloat(seed >> 8) / 16777216
            }
            let colors = (aurora ? [0x060a14,0x0b1424,0x080e1a] : [0x0c0d10,0x08090c,0x050608]).map { VGMaterial.color($0).cgColor }
            let space = CGColorSpaceCreateDeviceRGB()
            if let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil) {
                c.drawLinearGradient(g, start: .zero, end: CGPoint(x: 80,y: 1100), options: [.drawsAfterEndLocation])
            }
            if aurora {
                for _ in 0..<290 {
                    let radius = 0.35 + noise() * 1.1
                    let y = noise() * 450
                    c.setFillColor(UIColor(white: 1, alpha: noise() * 0.44 * (1 - y/450)).cgColor)
                    c.fillEllipse(in: CGRect(x: noise() * 540, y: y, width: radius, height: radius))
                }
            } else {
                for _ in 0..<11 {
                    let x = noise() * 640 - 50
                    let y = noise() * 1240 - 70
                    let peak = CGPoint(x: x + noise() * 160, y: y - 120 - noise() * 235)
                    for i in -2...2 {
                        let edge = CGPoint(x: x + CGFloat(i) * 55, y: y + 100 * noise())
                        c.saveGState()
                        c.move(to: peak)
                        c.addLine(to: edge)
                        c.addLine(to: CGPoint(x: edge.x + 68, y: edge.y - 36))
                        c.closePath()
                        c.clip()
                        let tint = VGMaterial.color(0xb7bdce, 0.009 + noise() * 0.021)
                        if let g = CGGradient(colorsSpace: space, colors: [tint.cgColor,tint.withAlphaComponent(0).cgColor] as CFArray, locations: nil) {
                            c.drawLinearGradient(g, start: edge, end: peak, options: [])
                        }
                        c.restoreGState()
                    }
                }
            }
        }
    }

    private static func band(_ index: Int) -> UIImage {
        paint { c in
            let space = CGColorSpaceCreateDeviceRGB()
            let stops: [CGFloat] = [0,0.28,0.52,0.66,0.76,1]
            let hues = index == 0 ? [0x7b5cff,0x38d9f5,0x34f5c5,0x2ee59d] : [0x7b5cff,0x9b5de5,0x7b5cff,0x38d9f5]
            var ramps: [CGGradient] = []
            for color in hues {
                let colors = [0.0,0.16,0.53,0.98,0.32,0].map { VGMaterial.color(color, CGFloat($0)).cgColor }
                if let g = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops) { ramps.append(g) }
            }
            guard ramps.count == 4 else { return }
            for column in 0..<540 {
                let x = CGFloat(column)
                let u = x / 540
                let t = u * 7.6
                let ripple = 15 * sin(2.4 * t) + 8 * sin(4.5 * t + 0.4) + 3 * cos(9 * t)
                let height: CGFloat = index == 0 ? 320 - u * 134 + 51 * sin(t - 1) + ripple : 192 + 182 * u + 69 * cos(1.15 * t) + ripple * 0.67
                let rays = 0.85 + 0.08 * sin(x * 0.32) + 0.04 * sin(x * 0.89) + 0.03 * sin(x * 1.43)
                let gain: CGFloat = index == 0 ? 0.69 : 0.41
                let alpha = gain * rays * (0.76 + 0.24 * sin(t * 2.4 + 0.22))
                let span = 430 + 76 * cos(t * 1.7)
                let position = max(0, min(2.99, u * 3.8 - 0.59 + 0.32 * sin(t * 1.9)))
                let low = Int(position)
                let mix = position - CGFloat(low)
                c.saveGState()
                c.clip(to: CGRect(x: x, y: 0, width: 1, height: 1100))
                for i in 0...1 {
                    c.setAlpha(alpha * (i == 0 ? 1 - mix : mix))
                    c.drawLinearGradient(ramps[low + i], start: CGPoint(x: x, y: height - span * 0.66),
                                         end: CGPoint(x: x, y: height + span * 0.34), options: [])
                }
                c.restoreGState()
            }
        }
    }
}
