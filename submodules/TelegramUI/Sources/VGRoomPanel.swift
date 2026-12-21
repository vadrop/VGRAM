import UIKit
import AVFoundation

/// Only the floating strip handles touches. The original chat, keyboard, and message list remain interactive.
final class VGRoomPanel: UIView {
    let videoLayer = AVPlayerLayer()
    let title = UILabel()
    let detail = UILabel()
    let play = UIButton(type: .system)
    let nextButton = UIButton(type: .system)
    let add = UIButton(type: .system)
    let close = UIButton(type: .system)
    let fold = UIButton(type: .system)
    let progress = UISlider()
    let video: Bool
    private var compact = false
    private var shift: CGFloat = 0
    var detached: (() -> Void)?

    init(video: Bool, ru: Bool) {
        self.video = video
        super.init(frame: .zero)
        accessibilityIdentifier = "VGRAM.Together.Panel.v1"
        let glass = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterialDark))
        glass.isUserInteractionEnabled = false
        glass.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        glass.frame = bounds
        addSubview(glass)
        layer.cornerRadius = 21
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.6
        layer.borderColor = UIColor.white.withAlphaComponent(0.28).cgColor
        clipsToBounds = true
        videoLayer.backgroundColor = UIColor.black.cgColor
        videoLayer.videoGravity = .resizeAspect
        layer.addSublayer(videoLayer)
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        detail.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        title.textColor = .white
        detail.textColor = UIColor(white: 0.84, alpha: 1)
        addSubview(title)
        addSubview(detail)
        for (button, symbol, name) in [(play,"play.fill",ru ? "Пуск или пауза" : "Play or pause"),
                                       (nextButton,"forward.end.fill",ru ? "Дальше" : "Next"),
                                       (add,"text.badge.plus",ru ? "Играть следующую" : "Play next"),
                                       (fold,"chevron.up",ru ? "Свернуть или развернуть" : "Collapse or expand"),
                                       (close,"xmark",ru ? "Выйти" : "Leave")] {
            button.tintColor = .white
            button.setImage(UIImage(systemName: symbol), for: .normal)
            button.accessibilityLabel = name
            addSubview(button)
        }
        progress.minimumTrackTintColor = .white
        progress.maximumTrackTintColor = UIColor.white.withAlphaComponent(0.24)
        progress.accessibilityLabel = ru ? "Перемотка" : "Seek"
        addSubview(progress)
        fold.addTarget(self, action: #selector(toggle), for: .touchUpInside)
        let pan = UIPanGestureRecognizer(target: self, action: #selector(dragPanel(_:)))
        pan.delegate = self
        addGestureRecognizer(pan)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { detached?() }
    }

    @objc private func toggle() {
        compact.toggle()
        fold.setImage(UIImage(systemName: compact ? "chevron.down" : "chevron.up"), for: .normal)
        position()
    }
    @objc private func dragPanel(_ pan: UIPanGestureRecognizer) {
        shift += pan.translation(in: superview).y
        pan.setTranslation(.zero, in: superview)
        position()
    }
    func position() {
        guard let host = superview else { return }
        let safe = host.bounds.inset(by: host.safeAreaInsets)
        let w = min(490, safe.width - 20)
        guard w > 0 else { return }
        let movie = video && !compact ? min(ceil(w * 9/16), max(0, safe.height * 0.40)) : 0
        let height = (compact ? 50.0 : 96.0) + movie
        let top = safe.minY + 52
        shift = min(max(0, shift), max(0, safe.maxY - top - height - 58))
        frame = CGRect(x: safe.midX - w/2, y: top + shift, width: w, height: height)
        setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width
        let y = max(0, bounds.height - (compact ? 50 : 96))
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        videoLayer.frame = CGRect(x: 0, y: 0, width: w, height: y)
        CATransaction.commit()
        play.frame = CGRect(x: 3, y: y+2, width: 45, height: 46)
        title.frame = CGRect(x: 49, y: y+6, width: max(0,w-140), height: 19)
        detail.frame = CGRect(x: 49, y: y+25, width: max(0,w-140), height: 18)
        fold.frame = CGRect(x: w-88, y: y+3, width: 44, height: 44)
        close.frame = CGRect(x: w-44, y: y+3, width: 44, height: 44)
        progress.frame = CGRect(x: 15, y: y+49, width: max(0,w-112), height: 40)
        nextButton.frame = CGRect(x: w-92, y: y+47, width: 44, height: 44)
        add.frame = CGRect(x: w-48, y: y+47, width: 44, height: 44)
        for view in [progress as UIView,nextButton,add] { view.isHidden = compact }
    }
}

extension VGRoomPanel: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        var node: UIView? = touch.view
        while let current = node, current !== self {
            if current is UIControl { return false }
            node = current.superview
        }
        return true
    }
}
