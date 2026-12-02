import Foundation
import UIKit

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

    private static var observer: NSObjectProtocol?
    private static var settingsObserver: NSObjectProtocol?
    private static var wasFaceDown = false

    /// Starts watching the phone's orientation (main thread, once).
    public static func start() {
        if observer != nil {
            return
        }
        UIDevice.current.beginGeneratingDeviceOrientationNotifications()
        observer = NotificationCenter.default.addObserver(forName: UIDevice.orientationDidChangeNotification, object: nil, queue: .main, using: { _ in
            let orientation = UIDevice.current.orientation
            guard isEnabled else {
                wasFaceDown = false
                isActive = false
                return
            }
            if orientation == .faceDown {
                wasFaceDown = true
            } else if wasFaceDown && orientation != .unknown {
                wasFaceDown = false
                isActive = !isActive
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            }
        })
        settingsObserver = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main, using: { _ in
            if !isEnabled && isActive {
                isActive = false
            }
        })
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
