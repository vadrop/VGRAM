import UIKit

/// Only VGRAM rows with help use these recognizers. Native ListView selection normally fires
/// on the first touch-up, too early to tell a navigation tap from a double tap.
final class VGRowHelpTap: NSObject {
    private var key: String?
    private var single: UITapGestureRecognizer?
    private var double: UITapGestureRecognizer?
    private var primary: (() -> Void)?
    private var help: (() -> Void)?

    func update(view: UIView, area: UIView, key: String, primary: @escaping () -> Void,
                help: (() -> Void)?, accessibilityName: String) {
        if help == nil {
            guard self.single != nil else { return }
            if let single = self.single { view.removeGestureRecognizer(single) }
            if let double = self.double { view.removeGestureRecognizer(double) }
            self.single = nil
            self.double = nil
            self.key = nil
            self.primary = nil
            self.help = nil
            area.accessibilityCustomActions = nil
            return
        }
        if self.single == nil || self.key != key {
            if let single = self.single { view.removeGestureRecognizer(single) }
            if let double = self.double { view.removeGestureRecognizer(double) }
            let single = UITapGestureRecognizer(target: self, action: #selector(activate(_:)))
            let double = UITapGestureRecognizer(target: self, action: #selector(toggleHelp(_:)))
            double.numberOfTapsRequired = 2
            single.require(toFail: double)
            view.addGestureRecognizer(double)
            view.addGestureRecognizer(single)
            self.single = single
            self.double = double
            self.key = key
        }
        self.primary = primary
        self.help = help
        // VoiceOver's double tap remains the standard primary action. Help is an Actions rotor item.
        area.accessibilityCustomActions = [UIAccessibilityCustomAction(name: accessibilityName, actionHandler: { [weak self] _ in
            guard let help = self?.help else { return false }
            help()
            return true
        })]
    }

    @objc private func activate(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, recognizer.view?.window != nil else { return }
        self.primary?()
    }

    @objc private func toggleHelp(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, recognizer.view?.window != nil else { return }
        self.help?()
    }
}
