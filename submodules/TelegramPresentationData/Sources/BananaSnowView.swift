// MARK: VGram — copied from BananaGram (decoder-dev/Telegram-iOS, GPL), which adapted it from Donutgram's DGSnowView.
import Foundation
import UIKit
import SwiftSignalKit
import CoreMotion

public enum BananaSnowSettings {
    public static let didChangeNotification = Notification.Name("BananaSnowSettings.didChange")
    // MARK: VGram — starts from the saved toggle
    private static let state = Atomic<Bool>(value: UserDefaults.standard.bool(forKey: "vadogram.bananaSnow"))
    public static var enabled: Bool {
        get { state.with { $0 } }
        set {
            let previous = state.swap(newValue)
            if previous != newValue { NotificationCenter.default.post(name: didChangeNotification, object: nil) }
        }
    }
}

/// Falling snow behind the Extras ▸ Profile and effects ▸ Snow toggle (`BananaSnowSettings.enabled`).
/// Adapted from Donutgram's `DGSnowView` (kittenello/Donutgram, `DGSnowEffect`).
///
/// It snows only while the toggle is on, the app is in the foreground and the view is in a window;
/// otherwise the view holds no flakes and no timer, so hosts keep it installed permanently. The parent
/// owns the frame, and the view never takes touches.
///
/// Every flake is a `CALayer` that Core Animation moves along a precomputed path, so the main thread
/// only works when flakes are born, a few times a second. Flakes can be born mid-flight, which lets
/// the snow fill the view at once whenever it (re)starts. The look follows Telegram Desktop's
/// `Ui::Snowflakes`: round dots and six-armed flakes.
public final class BananaSnowView: UIView {
    // MARK: VGram — the BananaGram snow, grown into seasonal effects: snow, sakura, summer fluff and
    // fireflies, autumn leaves, or the current season. Kind, amount, size, speed, colour and where it
    // shows are read from UserDefaults ("vadogram.particles*") and re-read on BananaSnowSettings.didChange.
    private struct Flake {
        let layer: CALayer
        let deathTime: Double
    }

    private struct Sprite {
        let image: CGImage?
        let minSide: CGFloat
        let maxSide: CGFloat
        let spins: Bool
        let blinks: Bool
        let weight: Double
    }

    private struct Config: Equatable {
        var kind: String
        var density: Double
        var size: CGFloat
        var speed: Double
        var direction: Double
        var color: String
    }

    private static let tickInterval: Double = 0.2
    /// Flakes born per second per point of width: about 50 in the air on a phone.
    private static let birthRatePerPoint: Double = 1.0 / 140.0
    private static let maxTickGap: Double = 2.0
    private static let keyframeInterval: Double = 0.5
    private static let minSpeed: Double = 28.0
    private static let maxSpeed: Double = 72.0

    /// Where this view lives: "chatList" or "chat". Each place can be turned off on its own.
    public var vgPlace: String = "chatList" {
        didSet {
            self.updateIsRunning()
        }
    }

    private var isDark = false
    private var isInBackground = false
    private var sprites: [Sprite]?
    private var config: Config = BananaSnowView.readConfig()
    private var flakes: [Flake] = []
    private var flakesSize = CGSize()
    private var timer: SwiftSignalKit.Timer?
    private var lastTickTime: Double = 0.0
    private var pendingBirths: Double = 0.0
    private var observers: [NSObjectProtocol] = []
    private var motionManager: CMMotionManager?

    override public init(frame: CGRect) {
        super.init(frame: frame)

        self.isOpaque = false
        self.isUserInteractionEnabled = false
        self.accessibilityElementsHidden = true
        self.clipsToBounds = true

        let notificationCenter = NotificationCenter.default
        self.observers.append(notificationCenter.addObserver(forName: BananaSnowSettings.didChangeNotification, object: nil, queue: .main, using: { [weak self] _ in
            guard let self else {
                return
            }
            let config = BananaSnowView.readConfig()
            if config != self.config {
                self.config = config
                self.sprites = nil
                if self.timer != nil {
                    self.refill()
                }
            }
            self.updateIsRunning()
        }))
        self.observers.append(notificationCenter.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main, using: { [weak self] _ in
            self?.isInBackground = true
            self?.updateIsRunning()
        }))
        self.observers.append(notificationCenter.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main, using: { [weak self] _ in
            guard let self else {
                return
            }
            self.isInBackground = false
            // The season may have turned while the app was away.
            let config = BananaSnowView.readConfig()
            if config != self.config {
                self.config = config
                self.sprites = nil
            }
            self.updateIsRunning()
        }))
        self.observers.append(notificationCenter.addObserver(forName: UIAccessibility.reduceMotionStatusDidChangeNotification, object: nil, queue: .main, using: { [weak self] _ in
            self?.updateIsRunning()
        }))
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        for observer in self.observers {
            NotificationCenter.default.removeObserver(observer)
        }
        self.timer?.invalidate()
        self.motionManager?.stopDeviceMotionUpdates()
    }

    // MARK: VGRAM — the theme's accent, for the "theme accent" colour choice
    private var accentColor: UIColor?

    public func update(isDark: Bool, accent: UIColor) {
        if let current = self.accentColor, current.isEqual(accent) {
        } else {
            self.accentColor = accent
            if self.config.color == "accent" {
                self.sprites = nil
                if !self.flakes.isEmpty {
                    self.refill()
                }
            }
        }
        self.update(isDark: isDark)
    }

    public func update(isDark: Bool) {
        if self.isDark == isDark {
            return
        }
        self.isDark = isDark
        self.sprites = nil
        if !self.flakes.isEmpty {
            self.refill()
        }
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()
        self.updateIsRunning()
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        self.updateIsRunning()
    }

    private static func readConfig() -> Config {
        let defaults = UserDefaults.standard
        var kind = defaults.string(forKey: "vadogram.particlesKind") ?? "snow"
        if kind == "auto" {
            let month = Calendar.current.component(.month, from: Date())
            switch month {
            case 3, 4, 5:
                kind = "sakura"
            case 6, 7, 8:
                kind = "summer"
            case 9, 10, 11:
                kind = "leaves"
            default:
                kind = "snow"
            }
        }
        func number(_ key: String, _ fallback: Double) -> Double {
            let value = defaults.double(forKey: key)
            return value > 0.0 ? value : fallback
        }
        return Config(
            kind: kind,
            density: number("vadogram.particlesDensity", 1.0),
            size: CGFloat(number("vadogram.particlesSize", 1.0)),
            speed: number("vadogram.particlesSpeed", 1.0),
            direction: (defaults.object(forKey: "vadogram.particleBearing") as? NSNumber)?.doubleValue ?? 180,
            color: defaults.string(forKey: "vadogram.particlesColor") ?? "mono"
        )
    }

    private var isPlaceEnabled: Bool {
        // MARK: VGRAM — "Effects everywhere": one layer over the whole app takes over from the per-screen ones
        let everywhere = UserDefaults.standard.bool(forKey: "vadogram.particlesEverywhere")
        if self.vgPlace == "everywhere" {
            return everywhere
        }
        if everywhere {
            return false
        }
        return (UserDefaults.standard.object(forKey: self.vgPlace == "chat" ? "vadogram.particlesChats" : "vadogram.particlesChatList") as? Bool) ?? true
    }

    private var birthRate: Double {
        var kindFactor = 1.0
        switch self.config.kind {
        case "leaves":
            kindFactor = 0.45
        case "sakura":
            kindFactor = 0.7
        case "summer":
            kindFactor = 0.6
        default:
            kindFactor = 1.0
        }
        return self.axis.span * BananaSnowView.birthRatePerPoint * self.config.density * kindFactor
    }

    private var kindSpeed: Double {
        switch self.config.kind {
        case "summer":
            return 0.45
        case "sakura":
            return 0.75
        case "leaves":
            return 0.9
        default:
            return 1.0
        }
    }

    private func updateIsRunning() {
        let shouldRun = self.window != nil && !self.isInBackground && !self.bounds.isEmpty && BananaSnowSettings.enabled && self.isPlaceEnabled && !UIAccessibility.isReduceMotionEnabled
        self.updateTilt(isRunning: shouldRun)
        if shouldRun {
            if self.timer == nil {
                let timer = SwiftSignalKit.Timer(timeout: BananaSnowView.tickInterval, repeat: true, completion: { [weak self] in
                    self?.tick()
                }, queue: Queue.mainQueue())
                self.timer = timer
                timer.start()
                self.refill()
            } else if self.flakesSize != self.bounds.size {
                self.refill()
            }
        } else if let timer = self.timer {
            timer.invalidate()
            self.timer = nil
            self.removeFlakes(where: { _ in true })
        }
    }

    /// MARK: VGram — with "Effects follow the tilt" on, the whole layer of particles shifts a little as the phone tilts.
    private func updateTilt(isRunning: Bool) {
        let enabled = isRunning && UserDefaults.standard.bool(forKey: "vadogram.particlesTilt")
        if enabled {
            if self.motionManager == nil {
                let manager = CMMotionManager()
                guard manager.isDeviceMotionAvailable else {
                    return
                }
                // MARK: VGRAM — 15 readings a second is plenty for a gentle shift, and a still phone redraws nothing
                manager.deviceMotionUpdateInterval = 1.0 / 15.0
                manager.startDeviceMotionUpdates(to: OperationQueue.main, withHandler: { [weak self] motion, _ in
                    guard let self, let motion, self.window != nil, !self.isHidden, self.alpha > 0.01 else {
                        return
                    }
                    let maxShift: CGFloat = 28.0
                    let x = max(-maxShift, min(maxShift, CGFloat(motion.gravity.x) * maxShift * 1.6))
                    let y = max(-maxShift, min(maxShift, CGFloat(motion.gravity.y + 0.6) * maxShift))
                    let current = self.layer.sublayerTransform
                    if abs(current.m41 - x) < 0.5 && abs(current.m42 - y) < 0.5 {
                        return
                    }
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    self.layer.sublayerTransform = CATransform3DMakeTranslation(x, y, 0.0)
                    CATransaction.commit()
                })
                self.motionManager = manager
            }
        } else if let manager = self.motionManager {
            manager.stopDeviceMotionUpdates()
            self.motionManager = nil
            self.layer.sublayerTransform = CATransform3DIdentity
        }
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let elapsed = now - self.lastTickTime
        if elapsed > BananaSnowView.maxTickGap {
            self.refill()
            return
        }
        self.lastTickTime = now

        self.removeFlakes(where: { $0.deathTime <= now })

        self.pendingBirths += self.birthRate * elapsed
        if self.pendingBirths < 1.0 {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        while self.pendingBirths >= 1.0 {
            self.pendingBirths -= 1.0
            self.addFlake(now: now, age: Double.random(in: 0.0 ... max(0.0, elapsed)))
        }
        CATransaction.commit()
    }

    private var axis: (x: Double, y: Double, span: Double, travel: Double) {
        let angle = self.config.direction * .pi / 180
        let x = sin(angle)
        let y = -cos(angle)
        let w = Double(self.bounds.width)
        let h = Double(self.bounds.height)
        return (x, y, w * abs(y) + h * abs(x), w * abs(x) + h * abs(y))
    }

    private func refill() {
        let now = CACurrentMediaTime()
        self.removeFlakes(where: { _ in true })
        self.flakesSize = self.bounds.size
        self.lastTickTime = now
        self.pendingBirths = 0.0

        let maxSide = 26.0 * Double(self.config.size)
        let slowest = BananaSnowView.minSpeed * self.kindSpeed * self.config.speed
        let longestFall = (self.axis.travel + 2.0 * maxSide) / max(1.0, slowest) + BananaSnowView.tickInterval
        let count = min(400, Int(self.birthRate * longestFall))

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for _ in 0 ..< count {
            self.addFlake(now: now, age: Double.random(in: 0.0 ..< longestFall))
        }
        CATransaction.commit()
    }

    private func pickSprite(_ sprites: [Sprite]) -> Sprite? {
        let total = sprites.reduce(0.0, { $0 + $1.weight })
        if total <= 0.0 {
            return sprites.first
        }
        var value = Double.random(in: 0.0 ..< total)
        for sprite in sprites {
            if value < sprite.weight {
                return sprite
            }
            value -= sprite.weight
        }
        return sprites.last
    }

    private func addFlake(now: Double, age: Double) {
        let size = self.bounds.size
        let sprites = self.currentSprites()
        guard let sprite = self.pickSprite(sprites) else {
            return
        }
        // Nearer flakes are bigger, faster and brighter.
        let depth = Double.random(in: 0.0 ... 1.0)
        let side: CGFloat = (sprite.minSide + (sprite.maxSide - sprite.minSide) * CGFloat(depth)) * self.config.size
        let speed = (BananaSnowView.minSpeed + (BananaSnowView.maxSpeed - BananaSnowView.minSpeed) * depth) * self.kindSpeed * self.config.speed

        let startY = -Double(side) - speed * BananaSnowView.tickInterval
        let axis = self.axis
        let fallDistance = axis.travel + Double(side) - startY
        let duration = fallDistance / speed
        if age >= duration {
            return
        }

        let driftShare = self.config.kind == "leaves" ? 0.3 : 0.18
        let drift = Double.random(in: -driftShare ... driftShare) * fallDistance
        let startX = Double.random(in: 0.0 ... axis.span) - drift / 2.0
        let swayScale = (self.config.kind == "leaves" || self.config.kind == "sakura") ? 2.2 : 1.0
        let swayAmplitude = ((sprite.spins ? 5.0 : 3.0) + 8.0 * Double.random(in: 0.0 ... 1.0)) * swayScale
        let swayPeriod = Double.random(in: 3.0 ... 6.0)
        let swayPhase = Double.random(in: 0.0 ..< 2.0 * Double.pi)

        let steps = max(1, Int((duration / BananaSnowView.keyframeInterval).rounded(.up)))
        var points: [NSValue] = []
        points.reserveCapacity(steps + 1)
        var endPoint = CGPoint()
        for i in 0 ... steps {
            let progress = Double(i) / Double(steps)
            let time = duration * progress
            let x = startX + drift * progress + swayAmplitude * sin(2.0 * Double.pi * time / swayPeriod + swayPhase)
            let y = startY + fallDistance * progress
            let cross = x - axis.span / 2
            let along = y - axis.travel / 2
            endPoint = CGPoint(x: Double(size.width) / 2 + axis.y * cross + axis.x * along,
                               y: Double(size.height) / 2 - axis.x * cross + axis.y * along)
            points.append(NSValue(cgPoint: endPoint))
        }

        let flakeLayer = CALayer()
        flakeLayer.contents = sprite.image
        flakeLayer.contentsGravity = .resizeAspect
        flakeLayer.bounds = CGRect(origin: CGPoint(), size: CGSize(width: side, height: side))
        flakeLayer.position = endPoint
        flakeLayer.opacity = Float(0.45 + 0.55 * depth)

        self.layer.addSublayer(flakeLayer)
        let beginTime = flakeLayer.convertTime(now, from: nil) - age

        let fall = CAKeyframeAnimation(keyPath: "position")
        fall.values = points
        fall.calculationMode = .cubic
        fall.duration = duration
        fall.beginTime = beginTime
        BananaSnowView.limitFrameRate(fall)
        flakeLayer.add(fall, forKey: "fall")

        if sprite.spins {
            let startAngle = Double.random(in: 0.0 ..< 2.0 * Double.pi)
            let spin = CABasicAnimation(keyPath: "transform.rotation.z")
            spin.fromValue = startAngle as NSNumber
            spin.toValue = (startAngle + Double.random(in: -0.9 ... 0.9) * duration) as NSNumber
            spin.duration = duration
            spin.beginTime = beginTime
            BananaSnowView.limitFrameRate(spin)
            flakeLayer.add(spin, forKey: "spin")
        }
        if sprite.blinks {
            let blink = CABasicAnimation(keyPath: "opacity")
            blink.fromValue = 0.15 as NSNumber
            blink.toValue = 1.0 as NSNumber
            blink.duration = Double.random(in: 0.8 ... 1.8)
            blink.autoreverses = true
            blink.repeatCount = Float.infinity
            blink.beginTime = beginTime + Double.random(in: 0.0 ... 1.5)
            BananaSnowView.limitFrameRate(blink)
            flakeLayer.add(blink, forKey: "blink")
        }

        self.flakes.append(Flake(layer: flakeLayer, deathTime: now - age + duration))
    }

    private func removeFlakes(where predicate: (Flake) -> Bool) {
        if !self.flakes.contains(where: predicate) {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.flakes.removeAll(where: { flake in
            if predicate(flake) {
                flake.layer.removeFromSuperlayer()
                return true
            } else {
                return false
            }
        })
        CATransaction.commit()
    }

    /// "mono": white on dark, grey on light. "natural": the season's own colours. A hex: everything in that colour.
    private func color(natural: UIColor, lightNatural: UIColor? = nil) -> UIColor {
        switch self.config.color {
        case "natural":
            return self.isDark ? natural : (lightNatural ?? natural)
        case "mono", "":
            return self.isDark ? .white : UIColor(white: 0.55, alpha: 1.0)
        case "accent":
            return self.accentColor ?? (self.isDark ? .white : UIColor(white: 0.55, alpha: 1.0))
        default:
            if self.config.color.count == 6, let value = UInt32(self.config.color, radix: 16) {
                return UIColor(red: CGFloat((value >> 16) & 0xff) / 255.0, green: CGFloat((value >> 8) & 0xff) / 255.0, blue: CGFloat(value & 0xff) / 255.0, alpha: 1.0)
            }
            return self.isDark ? .white : UIColor(white: 0.55, alpha: 1.0)
        }
    }

    private static func rgb(_ value: UInt32) -> UIColor {
        return UIColor(red: CGFloat((value >> 16) & 0xff) / 255.0, green: CGFloat((value >> 8) & 0xff) / 255.0, blue: CGFloat(value & 0xff) / 255.0, alpha: 1.0)
    }

    private func currentSprites() -> [Sprite] {
        if let sprites = self.sprites {
            return sprites
        }
        let sprites: [Sprite]
        switch self.config.kind {
        case "sakura":
            let petal = self.color(natural: BananaSnowView.rgb(0xffc4d6), lightNatural: BananaSnowView.rgb(0xf4a6bf))
            let blossom = self.color(natural: BananaSnowView.rgb(0xffb3c9), lightNatural: BananaSnowView.rgb(0xee94b2))
            sprites = [
                Sprite(image: BananaSnowView.makePetal(color: petal), minSide: 7.0, maxSide: 13.0, spins: true, blinks: false, weight: 3.0),
                Sprite(image: BananaSnowView.makeBlossom(color: blossom), minSide: 10.0, maxSide: 18.0, spins: true, blinks: false, weight: 1.0)
            ]
        case "leaves":
            let colors: [UIColor] = [
                self.color(natural: BananaSnowView.rgb(0xe8772e)),
                self.color(natural: BananaSnowView.rgb(0xc9442c)),
                self.color(natural: BananaSnowView.rgb(0xe2b12f))
            ]
            sprites = colors.map { color in
                return Sprite(image: BananaSnowView.makeLeaf(color: color), minSide: 12.0, maxSide: 24.0, spins: true, blinks: false, weight: 1.0)
            }
        case "summer":
            let fluff = self.color(natural: .white, lightNatural: UIColor(white: 0.6, alpha: 1.0))
            let firefly = self.color(natural: BananaSnowView.rgb(0xf3ee8a), lightNatural: BananaSnowView.rgb(0xd8b928))
            sprites = [
                Sprite(image: BananaSnowView.makeFluff(color: fluff), minSide: 10.0, maxSide: 18.0, spins: true, blinks: false, weight: 2.0),
                Sprite(image: BananaSnowView.makeGlow(color: firefly), minSide: 6.0, maxSide: 12.0, spins: false, blinks: true, weight: 1.0)
            ]
        default:
            let snow = self.color(natural: .white, lightNatural: UIColor(red: 0.56, green: 0.71, blue: 0.9, alpha: 1.0))
            sprites = [
                Sprite(image: BananaSnowView.makeDot(color: snow), minSide: 2.5, maxSide: 6.5, spins: false, blinks: false, weight: 0.6),
                Sprite(image: BananaSnowView.makeSnowflake(color: snow), minSide: 8.0, maxSide: 14.0, spins: true, blinks: false, weight: 0.4)
            ]
        }
        self.sprites = sprites
        return sprites
    }

    private static func limitFrameRate(_ animation: CAAnimation) {
        if #available(iOS 15.0, *) {
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 30.0, maximum: 60.0, preferred: 60.0)
        }
    }

    private static func makeDot(color: UIColor) -> CGImage? {
        let size = CGSize(width: 8.0, height: 8.0)
        return UIGraphicsImageRenderer(size: size).image { context in
            color.setFill()
            context.cgContext.fillEllipse(in: CGRect(origin: CGPoint(), size: size))
        }.cgImage
    }

    /// A sakura petal: a rounded drop with a small notch at its tip.
    private static func makePetal(color: UIColor) -> CGImage? {
        let size = CGSize(width: 24.0, height: 24.0)
        return UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 12.0, y: 23.0))
            path.addCurve(to: CGPoint(x: 9.5, y: 2.0), controlPoint1: CGPoint(x: 2.0, y: 17.0), controlPoint2: CGPoint(x: 3.0, y: 4.0))
            path.addLine(to: CGPoint(x: 12.0, y: 5.0))
            path.addLine(to: CGPoint(x: 14.5, y: 2.0))
            path.addCurve(to: CGPoint(x: 12.0, y: 23.0), controlPoint1: CGPoint(x: 21.0, y: 4.0), controlPoint2: CGPoint(x: 22.0, y: 17.0))
            path.close()
            color.setFill()
            path.fill()
            cg.setFillColor(UIColor(white: 1.0, alpha: 0.25).cgColor)
            cg.fillEllipse(in: CGRect(x: 9.0, y: 12.0, width: 6.0, height: 8.0))
        }.cgImage
    }

    /// A five-petal blossom with a darker heart.
    private static func makeBlossom(color: UIColor) -> CGImage? {
        let size = CGSize(width: 32.0, height: 32.0)
        return UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            cg.translateBy(x: 16.0, y: 16.0)
            color.setFill()
            for _ in 0 ..< 5 {
                cg.rotate(by: CGFloat.pi * 2.0 / 5.0)
                cg.fillEllipse(in: CGRect(x: -5.0, y: -15.0, width: 10.0, height: 13.0))
            }
            cg.setFillColor(color.withAlphaComponent(0.55).cgColor)
            cg.fillEllipse(in: CGRect(x: -3.5, y: -3.5, width: 7.0, height: 7.0))
            cg.setFillColor(UIColor(white: 1.0, alpha: 0.6).cgColor)
            cg.fillEllipse(in: CGRect(x: -1.5, y: -1.5, width: 3.0, height: 3.0))
        }.cgImage
    }

    /// An autumn leaf: a pointed oval with a stem and a vein.
    private static func makeLeaf(color: UIColor) -> CGImage? {
        let size = CGSize(width: 32.0, height: 32.0)
        return UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 4.0, y: 28.0))
            path.addCurve(to: CGPoint(x: 29.0, y: 3.0), controlPoint1: CGPoint(x: 2.0, y: 12.0), controlPoint2: CGPoint(x: 14.0, y: 3.0))
            path.addCurve(to: CGPoint(x: 4.0, y: 28.0), controlPoint1: CGPoint(x: 29.0, y: 18.0), controlPoint2: CGPoint(x: 20.0, y: 30.0))
            path.close()
            color.setFill()
            path.fill()
            cg.setStrokeColor(UIColor(white: 0.0, alpha: 0.28).cgColor)
            cg.setLineWidth(1.2)
            cg.setLineCap(.round)
            cg.move(to: CGPoint(x: 1.0, y: 31.0))
            cg.addLine(to: CGPoint(x: 24.0, y: 8.0))
            cg.strokePath()
        }.cgImage
    }

    /// A dandelion seed: a small body with thin rays and dots at their ends.
    private static func makeFluff(color: UIColor) -> CGImage? {
        let size = CGSize(width: 30.0, height: 30.0)
        return UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            cg.translateBy(x: 15.0, y: 15.0)
            cg.setStrokeColor(color.withAlphaComponent(0.8).cgColor)
            cg.setFillColor(color.cgColor)
            cg.setLineWidth(0.8)
            for i in 0 ..< 10 {
                let angle = CGFloat(i) * CGFloat.pi * 2.0 / 10.0
                let end = CGPoint(x: cos(angle) * 12.0, y: sin(angle) * 12.0)
                cg.move(to: CGPoint())
                cg.addLine(to: end)
                cg.strokePath()
                cg.fillEllipse(in: CGRect(x: end.x - 1.0, y: end.y - 1.0, width: 2.0, height: 2.0))
            }
            cg.fillEllipse(in: CGRect(x: -2.0, y: -2.0, width: 4.0, height: 4.0))
        }.cgImage
    }

    /// A firefly: a soft glowing dot.
    private static func makeGlow(color: UIColor) -> CGImage? {
        let size = CGSize(width: 24.0, height: 24.0)
        return UIGraphicsImageRenderer(size: size).image { context in
            let cg = context.cgContext
            let colors = [color.cgColor, color.withAlphaComponent(0.35).cgColor, color.withAlphaComponent(0.0).cgColor] as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.3, 1.0]) {
                cg.drawRadialGradient(gradient, startCenter: CGPoint(x: 12.0, y: 12.0), startRadius: 0.0, endCenter: CGPoint(x: 12.0, y: 12.0), endRadius: 12.0, options: [])
            }
        }.cgImage
    }

    /// Telegram Desktop's `PrepareSnowflake`: six arms, each with two short branches at two thirds of its length.
    private static func makeSnowflake(color: UIColor) -> CGImage? {
        let lineWidth: CGFloat = 1.2
        let armLength: CGFloat = 6.0
        let branchLength: CGFloat = armLength / 3.0
        let branchAngle: CGFloat = CGFloat.pi / 6.0
        let side = (armLength + lineWidth / 2.0) * 2.0

        let armEnd = CGPoint(x: 0.0, y: -armLength)
        let branchStart = CGPoint(x: 0.0, y: -armLength * 2.0 / 3.0)
        let branchEnds = [
            CGPoint(x: branchStart.x + branchLength * cos(-branchAngle), y: branchStart.y + branchLength * sin(-branchAngle)),
            CGPoint(x: branchStart.x + branchLength * cos(branchAngle - CGFloat.pi), y: branchStart.y + branchLength * sin(branchAngle - CGFloat.pi))
        ]

        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let cgContext = context.cgContext
            cgContext.setStrokeColor(color.cgColor)
            cgContext.setLineWidth(lineWidth)
            cgContext.setLineCap(.round)
            cgContext.translateBy(x: side / 2.0, y: side / 2.0)
            for _ in 0 ..< 6 {
                cgContext.rotate(by: CGFloat.pi / 3.0)
                cgContext.move(to: CGPoint())
                cgContext.addLine(to: armEnd)
                for branchEnd in branchEnds {
                    cgContext.move(to: branchStart)
                    cgContext.addLine(to: branchEnd)
                }
            }
            cgContext.strokePath()
        }.cgImage
    }
}
