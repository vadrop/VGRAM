import Foundation
import UIKit
import CoreMotion

/// The glass finish is independent of the palette and light/dark appearance.
public enum VGMaterial: String {
    case crystal = "vgram.material.crystal"
    case aurora = "vgram.material.aurora"

    public static let preference = "vg.material"
    public static var current: VGMaterial? {
        guard VGQuartz.enabled else { return nil }
        let prefs = UserDefaults.standard
        if let key = prefs.string(forKey: preference), let material = VGMaterial(rawValue: key) { return material }
        // Only old profiles have no separate finish. Remember the interpretation before editing colors.
        return VGQuartz.color == 0xff34f5c5 ? .aurora : .crystal
    }

    /// Old installations could also have a standalone toggle without a named finish.
    public static func retireLegacyFinishes() {
        let prefs = UserDefaults.standard
        let stored = prefs.string(forKey: preference)
        guard stored == VGMaterial.crystal.rawValue || stored == VGMaterial.aurora.rawValue || prefs.bool(forKey: "vg.quartz") else { return }
        prefs.set("off", forKey: preference)
        prefs.set(false, forKey: "vg.quartz")
        prefs.removeObject(forKey: "vg.quartz.power")
    }

    static var motion: Bool {
        !UIAccessibility.isReduceMotionEnabled && !ProcessInfo.processInfo.isLowPowerModeEnabled &&
            !UserDefaults.standard.bool(forKey: "vadogram.extra.staticQuartz")
    }

    static func color(_ rgb: Int, _ alpha: CGFloat = 1) -> UIColor {
        UIColor(red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255,
                blue: CGFloat(rgb & 255) / 255, alpha: alpha)
    }

    // One observer for all moving rims. Static avatar, badge and bubble artwork never joins this set.
    private final class Lighting: NSObject {
        let lights = NSHashTable<CALayer>.weakObjects()
        var paused = false
        let worlds = NSHashTable<UIView>.weakObjects()
        private let sensor = CMMotionManager()
        private var neutral: CMQuaternion?
        private var lean = CGPoint.zero
        var phase: CGFloat = 0
        func updateSensor() {
            guard !paused, VGMaterial.motion, !UIAccessibility.isReduceTransparencyEnabled,
                  VGMaterial.current == .crystal, worlds.allObjects.contains(where: { $0.window != nil }),
                  sensor.isDeviceMotionAvailable else {
                sensor.stopDeviceMotionUpdates()
                neutral = nil
                lean = .zero
                return
            }
            if sensor.isDeviceMotionActive { return }
            sensor.deviceMotionUpdateInterval = 1.0 / 30
            sensor.startDeviceMotionUpdates(to: .main) { [weak self] sample, _ in
                guard let self, let q = sample?.attitude.quaternion, !self.paused else { return }
                guard let n = self.neutral else { self.neutral = q; return }
                // Relative attitude in the phone's local coordinates. q and -q describe the same rotation.
                let sign = q.w*n.w + q.x*n.x + q.y*n.y + q.z*n.z < 0 ? -1.0 : 1.0
                let x = sign * (n.w*q.x - n.x*q.w - n.y*q.z + n.z*q.y)
                let y = sign * (n.w*q.y + n.x*q.z - n.y*q.w - n.z*q.x)
                let z = sign * (n.w*q.z - n.x*q.y + n.y*q.x - n.z*q.w)
                let dx = CGFloat(atan(6*y) + atan(3*z))
                let dy = CGFloat(atan(6*x))
                if abs(self.lean.x - dx) + abs(self.lean.y - dy) < 0.007 { return }
                self.lean.x += 0.32 * (dx - self.lean.x)
                self.lean.y += 0.32 * (dy - self.lean.y)
                self.reflect()
            }
        }

        func reflect() {
            guard !paused else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            defer { CATransaction.commit() }
            let turn = lean.x - 0.77 * lean.y + phase
            for light in lights.allObjects where light.superlayer != nil {
                guard let facets = light.sublayers?.first, facets.name == "VG.specular" else { continue }
                let shift = min(32, light.bounds.width * 0.2) * sin(turn)
                facets.setAffineTransform(CGAffineTransform(rotationAngle: turn))
                facets.opacity = 0.76 + Float(0.22 * sin(2.3 * turn))
                if let beam = light.sublayers?.last {
                    beam.setAffineTransform(CGAffineTransform(translationX: shift, y: 0))
                }
            }
        }
        override init() {
            super.init()
            let center = NotificationCenter.default
            center.addObserver(self, selector: #selector(stop), name: UIApplication.willResignActiveNotification, object: nil)
            center.addObserver(self, selector: #selector(start), name: UIApplication.didBecomeActiveNotification, object: nil)
        }
        @objc private func stop() {
            paused = true
            updateSensor()
            for light in lights.allObjects { VGMaterial.pause(light, true) }
        }
        @objc private func start() {
            paused = false
            updateSensor()
            for light in lights.allObjects { VGMaterial.pause(light, false) }
        }
    }

    static func pause(_ layer: CALayer, _ pause: Bool) {
        guard pause != (layer.speed == 0) else { return }
        if pause {
            let time = layer.convertTime(CACurrentMediaTime(), from: nil)
            layer.speed = 0
            layer.timeOffset = time
        } else {
            let frozen = layer.timeOffset
            layer.speed = 1
            layer.timeOffset = 0
            layer.beginTime = 0
            layer.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) - frozen
        }
    }

    private static let lighting = Lighting()

    /// Driven by the visible list only. Offset the light, never the controls or hit rectangles.
    public static func scroll(_ offset: CGFloat) {
        guard current == .crystal, motion, offset.isFinite else { return }
        lighting.phase = 0.88 * sin(offset * 0.012)
        lighting.reflect()
    }

    static func observeTilt(in view: UIView, visible: Bool) {
        if visible { lighting.worlds.add(view) } else { lighting.worlds.remove(view) }
        lighting.updateSensor()
    }

    // Two opposite silver lobes and a sharper secondary reflection. Only the bevel receives light.
    func illuminate(_ host: CALayer, outline: CGPath, width: CGFloat, delay: Double) -> CALayer {
        let holder = CALayer()
        holder.frame = host.bounds
        let mask = CAShapeLayer()
        mask.frame = holder.bounds
        mask.path = outline
        mask.fillColor = nil
        mask.strokeColor = UIColor.white.cgColor
        mask.lineWidth = width
        holder.mask = mask
        let light = CAGradientLayer()
        let w = holder.bounds.width
        let h = holder.bounds.height
        if self == .aurora {
            light.type = .conic
            light.startPoint = CGPoint(x: 0.5, y: 0.5)
            light.endPoint = CGPoint(x: 0.5, y: 0)
            light.colors = [0x34f5c5,0x38d9f5,0x9681ff,0xd4e8ff,0x34f5c5].map { VGMaterial.color($0).cgColor }
            let side = ceil(hypot(w, h)) + 2
            light.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            light.position = CGPoint(x: w / 2, y: h / 2)
            let turn = CABasicAnimation(keyPath: "transform.rotation.z")
            turn.byValue = Double.pi * 2
            turn.duration = 16
            turn.repeatCount = .infinity
            turn.beginTime = 1
            light.add(turn, forKey: "aurora.flow")
            let breath = CABasicAnimation(keyPath: "opacity")
            breath.fromValue = 0.38
            breath.toValue = 0.88
            breath.duration = 4
            breath.beginTime = 1
            breath.autoreverses = true
            breath.repeatCount = .infinity
            light.add(breath, forKey: "aurora.breathe")
        } else {
            let specular = CAGradientLayer()
            specular.name = "VG.specular"
            specular.type = .conic
            let side = ceil(hypot(w, h)) + 4
            specular.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            specular.position = CGPoint(x: w * 0.5, y: h * 0.5)
            specular.startPoint = CGPoint(x: 0.5, y: 0.5)
            specular.endPoint = CGPoint(x: 0.5, y: 0)
            specular.locations = [0,0.05,0.12,0.35,0.385,0.405,0.445,0.51,0.76,0.84,0.88,0.92,1]
            specular.colors = [0.06,0.25,0,0,0.26,0.94,0.18,0,0,0.24,1,0.25,0.06].map {
                VGMaterial.color(0xf2f7ff, CGFloat($0)).cgColor
            }
            specular.opacity = 0.76
            holder.addSublayer(specular)
            let band = max(28, w * 0.36)
            light.frame = CGRect(x: -band - 8, y: 0, width: band, height: h)
            light.startPoint = CGPoint(x: 0, y: 0.35)
            light.endPoint = CGPoint(x: 1, y: 0.65)
            light.colors = [0.0,0.12,0.87,0.19,0.0].map { UIColor(white: 1, alpha: CGFloat($0)).cgColor }
            let sweep = CAKeyframeAnimation(keyPath: "position.x")
            let right = w + band / 2 + 8
            sweep.values = [-band / 2 - 8, right, right]
            sweep.keyTimes = [0,0.52,1]
            sweep.duration = 6.8
            sweep.timeOffset = delay * 6.8
            sweep.repeatCount = .infinity
            light.add(sweep, forKey: "crystal.glint")
        }
        holder.addSublayer(light)
        host.addSublayer(holder)
        VGMaterial.lighting.lights.add(holder)
        if VGMaterial.lighting.paused { VGMaterial.pause(holder, true) }
        return holder
    }

    /// Passive press feedback, independent of the owner's tap, hold, pan and menu recognizers.
    public static func trackPress(on view: UIView) {
        guard !(view.gestureRecognizers ?? []).contains(where: { $0 is VGPressObserver }) else { return }
        let observer = VGPressObserver(target: nil, action: nil)
        observer.cancelsTouchesInView = false
        observer.delaysTouchesBegan = false
        observer.delaysTouchesEnded = false
        view.addGestureRecognizer(observer)
    }

    public static func pulse(_ layer: CALayer, at point: CGPoint, lens: Bool = false) {
        guard let material = current, motion, !layer.bounds.isEmpty else { return }
        let spring = CASpringAnimation(keyPath: lens ? "transform.scale.x" : "transform.scale")
        spring.fromValue = lens ? 0.90 : 0.95
        spring.toValue = 1
        spring.damping = 16
        spring.stiffness = 290
        spring.mass = 0.83
        spring.duration = min(0.52, spring.settlingDuration)
        if !lens {
            let down = CABasicAnimation(keyPath: "transform.scale")
            down.fromValue = 1
            down.toValue = 0.95
            down.duration = 0.075
            spring.beginTime = down.duration
            let press = CAAnimationGroup()
            press.animations = [down, spring]
            press.duration = down.duration + spring.duration
            layer.add(press, forKey: "vg.press")
        } else {
            layer.add(spring, forKey: "vg.lens")
        }
        let bloom = CAGradientLayer()
        bloom.type = .radial
        bloom.frame = layer.bounds
        bloom.cornerRadius = min(bloom.bounds.height, bloom.bounds.width) / 2
        bloom.masksToBounds = true
        let center = CGPoint(x: point.x / layer.bounds.width, y: point.y / layer.bounds.height)
        bloom.startPoint = center
        bloom.endPoint = CGPoint(x: center.x + 0.8, y: center.y + 1.1)
        let tint = color(material == .aurora ? 0x7affed : 0xffffff)
        bloom.colors = [tint.withAlphaComponent(0.38).cgColor, tint.withAlphaComponent(0).cgColor]
        bloom.opacity = 0
        let fade = CAKeyframeAnimation(keyPath: "opacity")
        fade.values = [0, 1, 0]
        fade.keyTimes = [0, 0.18, 1]
        fade.duration = 0.44
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        CATransaction.setCompletionBlock { [weak bloom] in bloom?.removeFromSuperlayer() }
        layer.addSublayer(bloom)
        bloom.add(fade, forKey: "vg.bloom")
        CATransaction.commit()
    }
}

private final class VGPressObserver: UIGestureRecognizer {
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let view = view, let touch = touches.first {
            VGMaterial.pulse(view.layer, at: touch.location(in: view))
        }
        state = .failed
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}

/// Aurora folders use the existing item's coordinates. No content or accessibility nodes are duplicated.
public final class VGFolderGlass: UIVisualEffectView {
    private let finish = VGQuartz()
    public init(style: UIBlurEffect.Style = .systemThinMaterialDark) {
        super.init(effect: UIBlurEffect(style: style))
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        clipsToBounds = true
    }
    public required init?(coder: NSCoder) { fatalError() }

    public func place(in host: UIView, frame: CGRect) {
        if superview !== host { host.insertSubview(self, at: 0) }
        self.frame = frame
        layer.cornerRadius = frame.height / 2
        finish.attach(contentView.layer, size: frame.size, radius: frame.height / 2, dark: true)
    }
}
