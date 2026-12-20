import Foundation
import UIKit
import SGSimpleSettings

final class AyuGramSwitcherBlur {
    private weak var blurView: UIView?

    func show(in window: UIWindow?) {
        guard AyuGramSettings.shared.extra.blurAppSwitcher, let window, self.blurView == nil else {
            return
        }
        let view = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
        view.frame = window.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.isUserInteractionEnabled = false
        window.addSubview(view)
        self.blurView = view
    }

    func hide() {
        guard let view = self.blurView else {
            return
        }
        self.blurView = nil
        UIView.animate(withDuration: 0.15, animations: {
            view.alpha = 0.0
        }, completion: { _ in
            view.removeFromSuperview()
        })
    }
}
