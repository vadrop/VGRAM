import UIKit

/// A cached sky and three overlapping curtains. No display link, per-frame drawing or row snapshots.
public final class VGWorldView: UIView {
    private let sky = CALayer()
    private let curtains = [CALayer(), CALayer(), CALayer()]
    public var dark = true {
        didSet { if dark != oldValue { rebuild() } }
    }
    private var generation = 0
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
            let height = bounds.height * CGFloat(VGAurora.height) / 1100
            curtain.bounds = CGRect(x: 0, y: 0, width: bounds.width * 1.24, height: height)
            curtain.position = CGPoint(x: bounds.midX, y: height / 2)
        }
        CATransaction.commit()
    }

    @objc private func rebuild() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        defer { sync() }
        generation += 1
        isHidden = material == nil
        backgroundColor = dark ? .black : UIColor(white:0.98,alpha:1)
        sky.opacity = dark ? 1 : 0.13
        for curtain in curtains {
            curtain.removeAllAnimations()
            if material != .aurora { curtain.contents = nil }
        }
        guard let material else { sky.contents = nil; return }
        sky.contents = material == .crystal ? Self.stone.cgImage : Self.night.cgImage
        guard material == .aurora else { return }
        let token = generation
        VGAuroraImages.renderQueue.async { [weak self] in
            _ = VGAuroraImages.bands
            DispatchQueue.main.async { [weak self] in
                guard let self, self.generation == token else { return }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                for (i, curtain) in self.curtains.enumerated() { curtain.contents = VGAuroraImages.bands[2-i] }
                CATransaction.commit()
            }
        }
        for (i, curtain) in curtains.enumerated() {
            let strength: Float = UIAccessibility.isReduceTransparencyEnabled ? 0.36 : (dark ? 0.99 : 0.74)
            curtain.opacity = strength
            guard VGMaterial.motion, !UIAccessibility.isReduceTransparencyEnabled else { continue }
            let direction: CGFloat = i == 1 ? 1 : -1
            let duration = [13.7,10.1,8.8][i]
            let drift = CABasicAnimation(keyPath: "transform")
            drift.fromValue = CATransform3DMakeTranslation(-CGFloat(11+i*5) * direction, 8 * direction, 0)
            var target = CATransform3DMakeScale(1.05, 1.075, 1)
            target.m21 = direction * 0.052
            target.m12 = -direction * 0.031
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
            breath.fromValue = strength * (i == 2 ? 0.82 : 0.56)
            breath.toValue = strength
            breath.duration = [7.3,4.9,6.2][i]
            breath.autoreverses = true
            breath.repeatCount = .infinity
            breath.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            breath.beginTime = 1
            curtain.add(breath, forKey: "vg.breathe")
        }
    }

    private static let stone = backdrop(aurora: false)
    private static let night = backdrop(aurora: true)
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

}

private enum VGAuroraImages {
    static let renderQueue = DispatchQueue(label: "VGRAM.sky", qos: .userInitiated)
    static let bands: [CGImage?] = (0...2).map { index -> CGImage? in
        let buffer = Data(VGAurora.rgba(index))
        guard let data = CGDataProvider(data: buffer as CFData) else { return nil }
        return CGImage(width: VGAurora.width, height: VGAurora.height, bitsPerComponent: 8,
                       bitsPerPixel: 32, bytesPerRow: VGAurora.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                       bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: data, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
