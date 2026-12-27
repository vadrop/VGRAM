import UIKit

/// A transient, rounded fill for the custom UIKit controls in VGRAM settings.
/// It follows UIControl's native tracking state, not another tap recognizer,
/// and lives behind every label/image so the selected state is untouched.
class VGSettingsPressButton: UIButton {
    private let pressedLayer = CALayer()

    /// Use the existing presentation theme's native highlight where available.
    /// On a live color/appearance preview, use a subtle contrast overlay.
    var pressBackgroundColor: UIColor? {
        didSet { updatePressGeometry() }
    }
    var pressFeedbackEnabled = true {
        didSet { if !pressFeedbackEnabled { clearPress() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        pressedLayer.opacity = 0
        pressedLayer.masksToBounds = true
        layer.insertSublayer(pressedLayer, at: 0)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var resolvedPressColor: UIColor {
        if let color = pressBackgroundColor {
            return color.resolvedColor(with: traitCollection)
        }
        // Lighten dark surfaces and darken light surfaces (including inverted
        // action buttons) without recoloring the label or selected border.
        var dark = traitCollection.userInterfaceStyle == .dark
        if let color = backgroundColor?.resolvedColor(with: traitCollection) {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, alpha: CGFloat = 0
            if color.getRed(&r, green: &g, blue: &b, alpha: &alpha), alpha > 0.8 {
                dark = r * 0.2126 + g * 0.7152 + b * 0.0722 < 0.5
            }
        }
        return UIColor(white: dark ? 1.0 : 0.0, alpha: dark ? 0.13 : 0.10)
    }

    private func updatePressGeometry() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pressedLayer.frame = bounds
        pressedLayer.cornerRadius = layer.cornerRadius
        pressedLayer.cornerCurve = layer.cornerCurve
        pressedLayer.maskedCorners = layer.maskedCorners
        pressedLayer.backgroundColor = resolvedPressColor.cgColor
        CATransaction.commit()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        updatePressGeometry()
    }

    private func updatePress(animatedRelease: Bool) {
        let pressed = pressFeedbackEnabled && isHighlighted && isEnabled && !isHidden && window != nil
        let from = pressedLayer.presentation()?.opacity ?? pressedLayer.opacity
        pressedLayer.removeAnimation(forKey: "VG.settings.press")
        updatePressGeometry()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pressedLayer.opacity = pressed ? 1 : 0
        CATransaction.commit()
        // Touch-down is immediate; releasing uses the native-style short fade.
        if !pressed && animatedRelease && from > 0 && window != nil && !UIAccessibility.isReduceMotionEnabled {
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = from
            fade.toValue = 0
            fade.duration = 0.15
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            pressedLayer.add(fade, forKey: "VG.settings.press")
        }
    }

    override var isHighlighted: Bool {
        didSet { if oldValue != isHighlighted { updatePress(animatedRelease: !isHighlighted) } }
    }

    override var isEnabled: Bool {
        didSet { if !isEnabled { clearPress() } }
    }

    override var isHidden: Bool {
        didSet { if isHidden { clearPress() } }
    }

    private func clearPress() {
        if isHighlighted { isHighlighted = false }
        updatePress(animatedRelease: false)
    }

    override func cancelTracking(with event: UIEvent?) {
        super.cancelTracking(with: event)
        clearPress()
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        super.endTracking(touch, with: event)
        if isHighlighted { isHighlighted = false }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { clearPress() }
    }
}

/// Let custom buttons light up immediately, while a drag cancels their normal
/// delivery. Keep UISlider, UISegmentedControl and other native controls intact.
final class VGSettingsPressScrollView: UIScrollView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        delaysContentTouches = false
        canCancelContentTouches = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func touchesShouldCancel(in view: UIView) -> Bool {
        var candidate: UIView? = view
        while let current = candidate, current !== self {
            if current is UIButton { return true }
            candidate = current.superview
        }
        return super.touchesShouldCancel(in: view)
    }
}
