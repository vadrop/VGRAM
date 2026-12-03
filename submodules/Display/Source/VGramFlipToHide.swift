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
        if !Thread.isMainThread {
            DispatchQueue.main.async {
                track(layer, radius: radius)
            }
            return
        }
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

    // MARK: VGRAM — hidden things look like Telegram's hidden text (item 137). The layer is cut out with an empty mask
    // (so the app's own fades and layouts can't bring it back), and a dust layer stands in its place: dots drawn only
    // where the layer has something, so text becomes lines of dots and an avatar a round cloud. The dots come from one
    // small snapshot per layer; they twinkle by cross-fading three ready frames at a low frame rate, so nothing is
    // simulated per particle and the GPU barely works. While the mode is on, frames and contents are re-checked
    // 6 times a second (only while on), and a layer is redrawn only when its size or contents change.
    private static let overlayKey = "vgFlipDust"
    private static let opacityKey = "vgFlipOpacity"
    private static let maskKey = "vgFlipMask"
    private static let signatureKey = "vgFlipSignature"
    private static let maskName = "vgFlipEmptyMask"
    private static var syncLink: CADisplayLink?
    private static let linkTarget = VGFlipLinkTarget()

    /// Hides a layer behind dots while the mode is on, shows it otherwise.
    public static func apply(to layer: CALayer, radius: CGFloat) {
        if isActive {
            hide(layer)
        } else {
            show(layer)
        }
        updateSyncLink()
    }

    private static func hide(_ layer: CALayer) {
        // A leftover from the older way (transparent layer) comes back first.
        if let opacity = layer.value(forKey: opacityKey) as? NSNumber {
            layer.opacity = opacity.floatValue
            layer.setValue(nil, forKey: opacityKey)
        }
        if layer.mask?.name != maskName {
            layer.setValue(layer.mask ?? NSNull(), forKey: maskKey)
            let empty = CALayer()
            empty.name = maskName
            layer.mask = empty
        }
        // Something the app itself keeps invisible gets no dots.
        guard let superlayer = layer.superlayer, layer.bounds.width > 1.0, layer.bounds.height > 1.0 else {
            removeDust(layer)
            return
        }
        let dust: CALayer
        if let existing = layer.value(forKey: overlayKey) as? CALayer {
            dust = existing
            if dust.superlayer !== superlayer {
                dust.removeFromSuperlayer()
                superlayer.insertSublayer(dust, above: layer)
            }
        } else {
            dust = CALayer()
            dust.name = "vgFlipDustLayer"
            layer.setValue(dust, forKey: overlayKey)
            superlayer.insertSublayer(dust, above: layer)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if dust.frame != layer.frame {
            dust.frame = layer.frame
        }
        dust.isHidden = layer.isHidden
        dust.opacity = layer.opacity
        CATransaction.commit()
        let signature = contentSignature(layer)
        if (layer.value(forKey: signatureKey) as? String) != signature || dust.animation(forKey: "vgTwinkle") == nil {
            layer.setValue(signature, forKey: signatureKey)
            redraw(dust, for: layer)
        }
    }

    private static func removeDust(_ layer: CALayer) {
        (layer.value(forKey: overlayKey) as? CALayer)?.removeFromSuperlayer()
        layer.setValue(nil, forKey: overlayKey)
        layer.setValue(nil, forKey: signatureKey)
    }

    /// Size plus the identity of the pictures in the layer and a little below it: when a list reuses a row for
    /// another chat, the pictures change and the dots are drawn again.
    private static func contentSignature(_ layer: CALayer) -> String {
        var parts: [String] = ["\(Int(layer.bounds.width))x\(Int(layer.bounds.height))"]
        var count = 0
        func visit(_ l: CALayer, depth: Int) {
            if count > 24 {
                return
            }
            if l.name == maskName || l.name == "vgFlipDustLayer" {
                return
            }
            if let contents = l.contents {
                parts.append("\(UInt(bitPattern: ObjectIdentifier(contents as AnyObject).hashValue))")
                count += 1
            }
            if depth < 3, let sublayers = l.sublayers {
                for sub in sublayers where !sub.isHidden {
                    visit(sub, depth: depth + 1)
                }
            }
        }
        visit(layer, depth: 0)
        return parts.joined(separator: ",")
    }

    /// Where the layer has something drawn, at half resolution (alpha only). Masks are not drawn by a snapshot, so a
    /// layer that shows nothing (all masked) counts as filled to its shape.
    private static func coverage(of layer: CALayer) -> (data: [UInt8], width: Int, height: Int, scale: CGFloat)? {
        let size = layer.bounds.size
        var scale: CGFloat = 0.5
        let maxPixels: CGFloat = 60000.0
        if size.width * size.height * scale * scale > maxPixels {
            scale = sqrt(maxPixels / (size.width * size.height))
        }
        let width = max(1, Int(ceil(size.width * scale)))
        let height = max(1, Int(ceil(size.height * scale)))
        var data = [UInt8](repeating: 0, count: width * height)
        let ok = data.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else {
                return false
            }
            context.translateBy(x: 0.0, y: CGFloat(height))
            context.scaleBy(x: scale, y: -scale)
            context.translateBy(x: -layer.bounds.minX, y: -layer.bounds.minY)
            layer.render(in: context)
            return true
        }
        if !ok {
            return nil
        }
        return (data, width, height, scale)
    }

    private static func redraw(_ dust: CALayer, for layer: CALayer) {
        let size = layer.bounds.size
        guard size.width > 1.0, size.height > 1.0, size.width * size.height < 2_000_000.0 else {
            return
        }
        let isRound = abs(size.width - size.height) < 2.0
        let roundRadius = isRound ? size.width / 2.0 : max(layer.cornerRadius, 0.0)
        var mask = coverage(of: layer)
        if let current = mask, !current.data.contains(where: { $0 > 40 }) {
            mask = nil
        }
        func covered(_ x: CGFloat, _ y: CGFloat) -> Bool {
            guard let mask else {
                // Nothing to read: fill the layer's own shape.
                if roundRadius > 0.0 {
                    let rect = CGRect(origin: .zero, size: size)
                    return UIBezierPath(roundedRect: rect, cornerRadius: roundRadius).contains(CGPoint(x: x, y: y))
                }
                return true
            }
            let px = Int(x * mask.scale)
            let py = Int(y * mask.scale)
            for dy in -1 ... 1 {
                for dx in -1 ... 1 {
                    let sx = px + dx
                    let sy = py + dy
                    if sx >= 0 && sy >= 0 && sx < mask.width && sy < mask.height && mask.data[sy * mask.width + sx] > 40 {
                        return true
                    }
                }
            }
            return false
        }
        // The places for dots, once; each frame keeps a different random part of them, slightly moved.
        let step: CGFloat = 2.6
        var spots: [CGPoint] = []
        var rowY = step / 2.0
        while rowY < size.height {
            var columnX = step / 2.0
            while columnX < size.width {
                if covered(columnX, rowY) {
                    spots.append(CGPoint(x: columnX, y: rowY))
                }
                columnX += step
            }
            rowY += step
        }
        if spots.isEmpty {
            dust.contents = nil
            dust.removeAnimation(forKey: "vgTwinkle")
            return
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2.0
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: size, format: format)
        var frames: [CGImage] = []
        for _ in 0 ..< 3 {
            let image = renderer.image { context in
                let cg = context.cgContext
                for spot in spots where Double.random(in: 0.0 ..< 1.0) < 0.62 {
                    let d = CGFloat.random(in: 1.1 ... 1.9)
                    let jx = CGFloat.random(in: -1.0 ... 1.0)
                    let jy = CGFloat.random(in: -1.0 ... 1.0)
                    cg.setFillColor(UIColor(white: 0.55, alpha: CGFloat.random(in: 0.55 ... 1.0)).cgColor)
                    cg.fillEllipse(in: CGRect(x: spot.x + jx - d / 2.0, y: spot.y + jy - d / 2.0, width: d, height: d))
                }
            }
            if let cgImage = image.cgImage {
                frames.append(cgImage)
            }
        }
        guard let first = frames.first else {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        dust.contents = first
        dust.contentsScale = 2.0
        dust.removeAnimation(forKey: "vgTwinkle")
        let animation = CAKeyframeAnimation(keyPath: "contents")
        animation.values = frames + [first]
        animation.duration = 2.4
        animation.calculationMode = .linear
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        animation.beginTime = CACurrentMediaTime() - Double.random(in: 0.0 ..< 2.4)
        if #available(iOS 15.0, *) {
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 8.0, maximum: 20.0, preferred: 15.0)
        }
        dust.add(animation, forKey: "vgTwinkle")
        CATransaction.commit()
    }

    private static func show(_ layer: CALayer) {
        removeDust(layer)
        if layer.mask?.name == maskName {
            let original = layer.value(forKey: maskKey)
            layer.mask = original as? CALayer
        }
        layer.setValue(nil, forKey: maskKey)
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
                link.preferredFramesPerSecond = 6
                link.add(to: .main, forMode: .common)
                syncLink = link
            }
        } else if let link = syncLink {
            link.invalidate()
            syncLink = nil
        }
    }

    /// Keeps each dust layer on its layer as lists scroll and rows are reused.
    fileprivate static func syncAll() {
        guard isActive else {
            updateSyncLink()
            return
        }
        for layer in tracked.allObjects {
            if layer.superlayer == nil {
                // A row taken off screen: its dots go with it.
                removeDust(layer)
                continue
            }
            hide(layer)
        }
    }
}

private final class VGFlipLinkTarget: NSObject {
    @objc func tick() {
        VGFlipToHide.syncAll()
    }
}
