import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A separate, explicit favorite action. It never changes the meaning of the help gesture.
public struct VGRowFavoriteAction {
    public let id: String
    let name: () -> String
    let isPinned: () -> Bool
    let toggle: () -> Void

    public init(id: String, name: @escaping () -> String, isPinned: @escaping () -> Bool, toggle: @escaping () -> Void) {
        self.id = id
        self.name = name
        self.isPinned = isPinned
        self.toggle = toggle
    }
}

// Keeps visual press tracking independent of gesture recognition. A row can
// highlight on touch-down even though the hold is still .possible.
final class VGRowPressedFeedback {
    var changed: ((Bool, CGPoint, Bool) -> Void)?
    private(set) var origin: CGPoint?

    func begin(at point: CGPoint) {
        guard self.origin == nil else { return }
        self.origin = point
        self.changed?(true, point, false)
    }

    func move(to point: CGPoint, allowableMovement: CGFloat) {
        guard let origin = self.origin else { return }
        if hypot(point.x - origin.x, point.y - origin.y) > allowableMovement {
            self.finish(animated: false)
        }
    }

    func finish(animated: Bool) {
        guard let origin = self.origin else { return }
        self.origin = nil
        self.changed?(false, origin, animated)
    }
}

// A marker also lets the containing favorites list decline its old hold gesture
// before it can compete with a row's own description gesture.
private final class VGRowDescriptionPress: UILongPressGestureRecognizer {
    let pressedFeedback = VGRowPressedFeedback()
    private var trackedTouch: UITouch?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        guard self.state == .possible, self.trackedTouch == nil, touches.count == 1, let touch = touches.first else {
            self.releasePressedFeedback(animated: false)
            return
        }
        self.trackedTouch = touch
        self.pressedFeedback.begin(at: touch.location(in: self.view))
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = self.trackedTouch, touches.contains(touch) {
            self.pressedFeedback.move(to: touch.location(in: self.view), allowableMovement: self.allowableMovement)
        }
        super.touchesMoved(touches, with: event)
        if self.state == .failed || self.state == .cancelled {
            self.releasePressedFeedback(animated: false)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        if let touch = self.trackedTouch, touches.contains(touch) {
            self.releasePressedFeedback(animated: true)
        }
        super.touchesEnded(touches, with: event)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        self.releasePressedFeedback(animated: false)
        super.touchesCancelled(touches, with: event)
    }

    override func reset() {
        self.releasePressedFeedback(animated: false)
        super.reset()
    }

    func releasePressedFeedback(animated: Bool) {
        self.trackedTouch = nil
        self.pressedFeedback.finish(animated: animated)
    }
}

public func vgRowHasDescriptionGesture(_ view: UIView) -> Bool {
    return view.gestureRecognizers?.contains { $0 is VGRowDescriptionPress && $0.isEnabled } ?? false
}

/// Only VGRAM rows with help use these recognizers. A short touch-up immediately
/// fails the hold recognizer; there is no second-tap timeout. A successful hold
/// suppresses the primary action, and a scrolling pan cancels both.
/// The expanded description has its own button. Highlight just that button;
/// the enclosing row recognizers deliberately decline its touches.
private final class VGRowFavoritePressButton: UIButton {
    var pressedColor: UIColor = .clear {
        didSet { if isHighlighted { backgroundColor = pressedColor } }
    }
    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            layer.removeAnimation(forKey: "backgroundColor")
            if isHighlighted {
                backgroundColor = pressedColor
            } else if window != nil && !UIAccessibility.isReduceMotionEnabled {
                UIView.animate(withDuration: 0.15, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                    self.backgroundColor = .clear
                }
            } else {
                backgroundColor = .clear
            }
        }
    }
    override func cancelTracking(with event: UIEvent?) {
        super.cancelTracking(with: event)
        isHighlighted = false
        layer.removeAnimation(forKey: "backgroundColor")
        backgroundColor = .clear
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil {
            isHighlighted = false
            layer.removeAnimation(forKey: "backgroundColor")
            backgroundColor = .clear
        }
    }
}

final class VGRowHelpTap: NSObject, UIGestureRecognizerDelegate {
    private var key: String?
    private var single: UITapGestureRecognizer?
    private var hold: VGRowDescriptionPress?
    private var primary: (() -> Void)?
    private var highlight: ((Bool, CGPoint, Bool) -> Void)?
    private var help: (() -> Void)?
    private var favorite: VGRowFavoriteAction?
    private weak var accessibilityArea: UIView?
    private var accessibilityName = ""
    private var favoriteButton: VGRowFavoritePressButton?

    func update(view: UIView, area: UIView, key: String, primary: @escaping () -> Void,
                help: (() -> Void)?, accessibilityName: String,
                favorite: VGRowFavoriteAction? = nil, favoriteFrame: CGRect? = nil, tintColor: UIColor = .label,
                favoriteHighlightColor: UIColor? = nil, highlight: ((Bool, CGPoint, Bool) -> Void)? = nil) {
        if help == nil {
            guard self.single != nil else { return }
            self.uninstall()
            return
        }
        if self.single == nil || self.key != key || self.single?.view !== view {
            self.uninstall()
            let single = UITapGestureRecognizer(target: self, action: #selector(activate(_:)))
            let hold = VGRowDescriptionPress(target: self, action: #selector(toggleHelp(_:)))
            hold.minimumPressDuration = 0.42
            hold.allowableMovement = 10.0
            hold.cancelsTouchesInView = true
            hold.delegate = self
            single.delegate = self
            // A quick lift-up fails a *hold*, unlike waiting for a second tap.
            single.require(toFail: hold)
            view.addGestureRecognizer(hold)
            view.addGestureRecognizer(single)
            self.single = single
            self.hold = hold
            self.key = key
        }
        self.primary = primary
        self.highlight = highlight
        self.hold?.pressedFeedback.changed = highlight
        self.help = help
        self.favorite = favorite
        self.accessibilityArea = area
        self.accessibilityName = accessibilityName
        if favorite != nil, let favoriteFrame {
            let button: VGRowFavoritePressButton
            if let current = self.favoriteButton {
                button = current
            } else {
                button = VGRowFavoritePressButton(frame: .zero)
                button.layer.cornerRadius = 9
                button.layer.cornerCurve = .continuous
                button.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
                button.contentHorizontalAlignment = .leading
                button.addTarget(self, action: #selector(toggleFavorite), for: .touchUpInside)
                // The same action is offered directly on the accessible row.
                button.isAccessibilityElement = false
                view.addSubview(button)
                self.favoriteButton = button
            }
            button.tintColor = tintColor
            button.setTitleColor(tintColor, for: .normal)
            button.pressedColor = favoriteHighlightColor ?? tintColor.withAlphaComponent(0.12)
            button.frame = favoriteFrame
            view.bringSubviewToFront(button)
        } else {
            self.favoriteButton?.removeFromSuperview()
            self.favoriteButton = nil
        }
        self.refreshActions()
    }

    private func uninstall() {
        if let single = self.single { single.view?.removeGestureRecognizer(single) }
        if let hold = self.hold {
            hold.releasePressedFeedback(animated: false)
            // Dispose even a currently fading highlight on a reused row.
            self.highlight?(false, .zero, false)
            hold.pressedFeedback.changed = nil
            hold.view?.removeGestureRecognizer(hold)
        }
        self.favoriteButton?.removeFromSuperview()
        self.accessibilityArea?.accessibilityCustomActions = nil
        self.single = nil
        self.hold = nil
        self.favoriteButton = nil
        self.accessibilityArea = nil
        self.key = nil
        self.primary = nil
        self.highlight = nil
        self.help = nil
        self.favorite = nil
    }

    private func refreshActions() {
        var actions = [UIAccessibilityCustomAction(name: self.accessibilityName, actionHandler: { [weak self] _ in
            guard let help = self?.help else { return false }
            help()
            return true
        })]
        if let favorite = self.favorite {
            self.favoriteButton?.setTitle((favorite.isPinned() ? "★  " : "☆  ") + favorite.name(), for: .normal)
            actions.append(UIAccessibilityCustomAction(name: favorite.name(), actionHandler: { [weak self] _ in
                guard let self, self.favorite != nil else { return false }
                self.toggleFavorite()
                return true
            }))
        }
        self.accessibilityArea?.accessibilityCustomActions = actions
    }

    // A dedicated button keeps its own native action. The regular VGRAM switch
    // is deliberately owned by the row recognizers, including the switch area.
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if let button = self.favoriteButton, let view = touch.view, view === button || view.isDescendant(of: button) {
            return false
        }
        return true
    }

    @objc private func activate(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, recognizer.view?.window != nil else { return }
        self.primary?()
    }

    @objc private func toggleHelp(_ recognizer: UILongPressGestureRecognizer) {
        guard recognizer.state == .began, recognizer.view?.window != nil else { return }
        self.hold?.releasePressedFeedback(animated: true)
        self.help?()
    }

    @objc private func toggleFavorite() {
        self.favorite?.toggle()
        self.refreshActions()
    }
}
