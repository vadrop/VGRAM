// MARK: VGRAM — frame rate counter (idea from AorusGram's "performance stats"). A small label in the top corner shows
// how many frames a second the app draws, so lag can be seen and compared. Off by default; it counts frames with one
// display link only while the switch is on and the app is on screen.
import Foundation
import UIKit
import Display

final class VGFpsMeter: NSObject {
    static let shared = VGFpsMeter()

    private weak var window: Window1?
    private var label: UILabel?
    private var link: CADisplayLink?
    private var frames = 0
    private var startTime: CFTimeInterval = 0.0
    private var observers: [NSObjectProtocol] = []

    private var isEnabled: Bool {
        return UserDefaults.standard.bool(forKey: "vadogram.fpsMeter")
    }

    func start(window: Window1?) {
        self.window = window
        if self.observers.isEmpty {
            self.observers.append(NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main, using: { [weak self] _ in
                self?.update()
            }))
            self.observers.append(NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { [weak self] _ in
                self?.update()
            }))
            self.observers.append(NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main, using: { [weak self] _ in
                self?.stop()
            }))
        }
        self.update()
    }

    private func update() {
        guard self.isEnabled, UIApplication.shared.applicationState != .background, let container = self.window?.hostView.containerView else {
            self.stop()
            return
        }
        if self.label == nil {
            let label = UILabel()
            label.font = UIFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .semibold)
            label.textColor = .white
            label.textAlignment = .center
            label.backgroundColor = UIColor(white: 0.0, alpha: 0.55)
            label.layer.cornerRadius = 6.0
            label.clipsToBounds = true
            label.isUserInteractionEnabled = false
            label.text = "— FPS"
            self.label = label
        }
        if let label = self.label {
            if label.superview !== container {
                container.addSubview(label)
            }
            let top = max(container.safeAreaInsets.top, 20.0) + 2.0
            label.frame = CGRect(x: container.bounds.width - 66.0, y: top, width: 56.0, height: 18.0)
            container.bringSubviewToFront(label)
        }
        if self.link == nil {
            self.frames = 0
            self.startTime = CACurrentMediaTime()
            let link = CADisplayLink(target: self, selector: #selector(self.tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    private func stop() {
        self.link?.invalidate()
        self.link = nil
        if !self.isEnabled {
            self.label?.removeFromSuperview()
        }
    }

    @objc private func tick(_ link: CADisplayLink) {
        self.frames += 1
        let elapsed = link.timestamp - self.startTime
        if elapsed >= 0.5 {
            let fps = Int((Double(self.frames) / elapsed).rounded())
            self.label?.text = "\(fps) FPS"
            self.label?.textColor = fps >= 50 ? UIColor(red: 0.55, green: 1.0, blue: 0.55, alpha: 1.0) : (fps >= 30 ? UIColor(red: 1.0, green: 0.85, blue: 0.4, alpha: 1.0) : UIColor(red: 1.0, green: 0.45, blue: 0.45, alpha: 1.0))
            self.frames = 0
            self.startTime = link.timestamp
            if let label = self.label, let container = label.superview {
                container.bringSubviewToFront(label)
            }
        }
    }
}
