import Foundation
import UIKit
import CoreMotion

// MARK: VGRAM — "hide by flipping", as in bank apps. With the switch on, putting the phone face down and turning it
// back hides everything personal behind drifting dots, like Telegram's hidden text: names, avatars, phone numbers, usernames, message previews and messages, in the chat
// list, chat header, chats, profiles, contacts and Settings. Buttons, interface icons and the input field stay sharp.
// Doing it again shows everything. Nothing is sent anywhere; the state lives on this phone only.
public enum VGFlipToHide {
    public static let changedNotification = Notification.Name("vadogram.flipToHideChanged")

    public static var isEnabled: Bool {
        return UserDefaults.standard.bool(forKey: "vadogram.flipToHide")
    }

    /// The hiding is on now.
    public private(set) static var isActive = false {
        didSet {
            if isActive != oldValue {
                for layer in tracked.allObjects {
                    let radius = (layer.value(forKey: "vgFlipRadius") as? NSNumber).flatMap { CGFloat($0.doubleValue) } ?? 8.0
                    apply(to: layer, radius: radius)
                }
                NotificationCenter.default.post(name: changedNotification, object: nil)
            }
        }
    }

    private static let tracked = NSHashTable<CALayer>.weakObjects()

    /// Keeps a layer blurred whenever the mode is on, from now until the layer goes away. Main thread.
    public static func track(_ layer: CALayer, radius: CGFloat = 8.0) {
        layer.setValue(radius as NSNumber, forKey: "vgFlipRadius")
        if !tracked.contains(layer) {
            tracked.add(layer)
        }
        apply(to: layer, radius: radius)
    }

    private static var settingsObserver: NSObjectProtocol?
    private static var activeObserver: NSObjectProtocol?
    private static var backgroundObserver: NSObjectProtocol?
    private static var motionManager: CMMotionManager?
    private static var wasFaceDown = false
    private static var started = false

    /// Starts watching for the phone being put face down (main thread, once). The screen-rotation lock hides
    /// "face down" from the system's orientation events, so gravity is read directly, 4 times a second, and only while
    /// the switch is on and VGRAM is on screen.
    public static func start() {
        if started {
            return
        }
        started = true
        settingsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main, using: { _ in
            if !isEnabled && isActive {
                isActive = false
            }
            updateMotion()
        })
        activeObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { _ in
            updateMotion()
        })
        backgroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main, using: { _ in
            stopMotion()
        })
        updateMotion()
    }

    private static func stopMotion() {
        if let manager = motionManager {
            manager.stopDeviceMotionUpdates()
            motionManager = nil
        }
        wasFaceDown = false
    }

    private static func updateMotion() {
        let shouldRun = isEnabled && UIApplication.shared.applicationState != .background
        if !shouldRun {
            stopMotion()
            return
        }
        if motionManager != nil {
            return
        }
        let manager = CMMotionManager()
        guard manager.isDeviceMotionAvailable else {
            return
        }
        manager.deviceMotionUpdateInterval = 0.25
        manager.startDeviceMotionUpdates(to: OperationQueue.main, withHandler: { motion, _ in
            guard let motion else {
                return
            }
            // Screen facing the floor: gravity points out of the screen
            let z = motion.gravity.z
            if z > 0.8 {
                wasFaceDown = true
            } else if wasFaceDown && z < -0.3 {
                wasFaceDown = false
                isActive = !isActive
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
        })
        motionManager = manager
    }

    // MARK: VGRAM — hidden things look like Telegram's hidden text: the layer itself goes transparent and a cloud of
    // drifting dots stands in its place (no frosted blur, no seams). The cloud is a sibling layer kept on the hidden
    // layer's frame; while the mode is on, frames are re-checked 8 times a second (only while on).
    private static let overlayKey = "vgFlipDust"
    private static let opacityKey = "vgFlipOpacity"
    private static var syncLink: CADisplayLink?
    private static let linkTarget = VGFlipLinkTarget()

    private static let dotImage: CGImage? = {
        let size = CGSize(width: 4.0, height: 4.0)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.cgContext.fillEllipse(in: CGRect(origin: .zero, size: size))
        }
        return image.cgImage
    }()

    /// Hides a layer behind drifting dots while the mode is on, shows it otherwise.
    public static func apply(to layer: CALayer, radius: CGFloat) {
        if isActive {
            hide(layer)
        } else {
            show(layer)
        }
        updateSyncLink()
    }

    private static func hide(_ layer: CALayer) {
        if layer.opacity != 0.0 {
            layer.setValue(layer.opacity as NSNumber, forKey: opacityKey)
            layer.opacity = 0.0
        }
        // Something the app itself keeps invisible gets no cloud.
        guard let superlayer = layer.superlayer, let original = layer.value(forKey: opacityKey) as? NSNumber, original.floatValue > 0.01 else {
            (layer.value(forKey: overlayKey) as? CAEmitterLayer)?.removeFromSuperlayer()
            layer.setValue(nil, forKey: overlayKey)
            return
        }
        let emitter: CAEmitterLayer
        if let existing = layer.value(forKey: overlayKey) as? CAEmitterLayer {
            emitter = existing
            if emitter.superlayer !== superlayer {
                emitter.removeFromSuperlayer()
                superlayer.insertSublayer(emitter, above: layer)
            }
        } else {
            emitter = CAEmitterLayer()
            emitter.emitterShape = .rectangle
            emitter.emitterMode = .surface
            emitter.renderMode = .unordered
            let cell = CAEmitterCell()
            cell.contents = dotImage
            cell.contentsScale = 2.0
            cell.scale = 0.35
            cell.scaleRange = 0.2
            cell.lifetime = 1.6
            cell.lifetimeRange = 0.6
            cell.velocity = 6.0
            cell.velocityRange = 6.0
            cell.emissionRange = .pi * 2.0
            cell.alphaRange = 0.3
            cell.alphaSpeed = -0.55
            cell.color = UIColor(white: 0.55, alpha: 0.95).cgColor
            emitter.emitterCells = [cell]
            layer.setValue(emitter, forKey: overlayKey)
            superlayer.insertSublayer(emitter, above: layer)
        }
        place(emitter, over: layer)
    }

    private static func place(_ emitter: CAEmitterLayer, over layer: CALayer) {
        let frame = layer.frame
        if emitter.frame == frame {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        emitter.frame = frame
        emitter.emitterPosition = CGPoint(x: frame.width / 2.0, y: frame.height / 2.0)
        emitter.emitterSize = frame.size
        let isRound = abs(frame.width - frame.height) < 2.0 && frame.width > 0.0
        emitter.cornerRadius = isRound ? frame.width / 2.0 : layer.cornerRadius
        emitter.masksToBounds = true
        // About one dot per 90 square points, so rows and avatars look evenly filled; capped for big areas.
        let area = max(0.0, frame.width * frame.height)
        emitter.birthRate = 1.0
        emitter.emitterCells?.first?.birthRate = Float(min(900.0, area / 90.0))
        CATransaction.commit()
    }

    private static func show(_ layer: CALayer) {
        if let emitter = layer.value(forKey: overlayKey) as? CAEmitterLayer {
            emitter.removeFromSuperlayer()
            layer.setValue(nil, forKey: overlayKey)
        }
        if let opacity = layer.value(forKey: opacityKey) as? NSNumber {
            layer.opacity = opacity.floatValue
            layer.setValue(nil, forKey: opacityKey)
        }
        // A blur left by an older build comes off too.
        if (layer.value(forKey: "vgFlipBlur") as? Bool) == true {
            if var filters = layer.filters, !filters.isEmpty {
                filters.removeLast()
                layer.filters = filters.isEmpty ? nil : filters
            }
            layer.setValue(false, forKey: "vgFlipBlur")
        }
    }

    private static func updateSyncLink() {
        if isActive {
            if syncLink == nil {
                let link = CADisplayLink(target: linkTarget, selector: #selector(VGFlipLinkTarget.tick))
                link.preferredFramesPerSecond = 8
                link.add(to: .main, forMode: .common)
                syncLink = link
            }
        } else if let link = syncLink {
            link.invalidate()
            syncLink = nil
        }
    }

    /// Keeps each cloud on its layer as lists scroll and rows are reused.
    fileprivate static func syncAll() {
        guard isActive else {
            updateSyncLink()
            return
        }
        for layer in tracked.allObjects {
            if layer.superlayer == nil {
                // A row taken off screen: its cloud goes with it.
                (layer.value(forKey: overlayKey) as? CAEmitterLayer)?.removeFromSuperlayer()
                continue
            }
            hide(layer)
            if let emitter = layer.value(forKey: overlayKey) as? CAEmitterLayer {
                emitter.isHidden = layer.isHidden
            }
        }
    }
}

private final class VGFlipLinkTarget: NSObject {
    @objc func tick() {
        VGFlipToHide.syncAll()
    }
}
