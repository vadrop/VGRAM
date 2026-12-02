import Foundation
import UIKit
import CoreMotion

// MARK: VGRAM — "hide by flipping", as in bank apps. With the switch on, putting the phone face down and turning it
// back blurs everything personal: names, avatars, phone numbers, usernames, message previews and messages, in the chat
// list, chat header, chats, profiles, contacts and Settings. Buttons, interface icons and the input field stay sharp.
// Doing it again shows everything. Nothing is sent anywhere; the state lives on this phone only.
public enum VGFlipToHide {
    public static let changedNotification = Notification.Name("vadogram.flipToHideChanged")

    public static var isEnabled: Bool {
        return UserDefaults.standard.bool(forKey: "vadogram.flipToHide")
    }

    /// The blur is on now.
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

    /// Blurs a layer while the mode is on, clears it otherwise.
    public static func apply(to layer: CALayer, radius: CGFloat) {
        let applied = (layer.value(forKey: "vgFlipBlur") as? Bool) ?? false
        if isActive {
            if !applied, let filter = CALayer.blur() {
                filter.setValue(radius as NSNumber, forKey: "inputRadius")
                layer.filters = (layer.filters ?? []) + [filter]
                layer.setValue(true, forKey: "vgFlipBlur")
            }
        } else if applied {
            // Only the blur added here comes off; any other filter on the layer stays.
            if var filters = layer.filters, !filters.isEmpty {
                filters.removeLast()
                layer.filters = filters.isEmpty ? nil : filters
            }
            layer.setValue(false, forKey: "vgFlipBlur")
        }
    }
}
