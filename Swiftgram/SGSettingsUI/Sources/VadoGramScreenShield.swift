// MARK: VadoGram — hides the app while the screen is being recorded or mirrored (idea from AorusGram, own code).
import Foundation
import UIKit
import SGSimpleSettings
import SGStrings

final class VadoGramScreenShield {
    static let shared = VadoGramScreenShield()

    private var window: UIWindow?
    private var observers: [NSObjectProtocol] = []
    private var started = false
    private var locale: String = "en"

    func start(locale: String) {
        self.locale = locale
        if self.started {
            self.update()
            return
        }
        self.started = true
        self.observers.append(NotificationCenter.default.addObserver(forName: UIScreen.capturedDidChangeNotification, object: nil, queue: .main, using: { [weak self] _ in
            self?.update()
        }))
        self.observers.append(NotificationCenter.default.addObserver(forName: AyuGramSettings.didChange, object: nil, queue: .main, using: { [weak self] _ in
            self?.update()
        }))
        self.observers.append(NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { [weak self] _ in
            self?.update()
        }))
        self.update()
    }

    private func isCaptured() -> Bool {
        for scene in UIApplication.shared.connectedScenes {
            if let windowScene = scene as? UIWindowScene, windowScene.screen.isCaptured {
                return true
            }
        }
        return false
    }

    private func update() {
        let shouldHide = VadoGramSettings.hideOnScreenRecording && self.isCaptured()
        if shouldHide {
            self.show()
        } else {
            self.window?.isHidden = true
            self.window = nil
        }
    }

    private func show() {
        if self.window != nil {
            return
        }
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            return
        }
        let window = UIWindow(windowScene: scene)
        window.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 100.0)
        let controller = UIViewController()
        controller.view.backgroundColor = .black
        let label = UILabel()
        label.text = i18n("VadoGram.ScreenShield.Text", self.locale)
        label.textColor = UIColor(white: 1.0, alpha: 0.7)
        label.font = UIFont.systemFont(ofSize: 17.0, weight: .medium)
        label.numberOfLines = 0
        label.textAlignment = .center
        label.translatesAutoresizingMaskIntoConstraints = false
        controller.view.addSubview(label)
        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: controller.view.centerXAnchor),
            label.centerYAnchor.constraint(equalTo: controller.view.centerYAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: controller.view.leadingAnchor, constant: 32.0),
            label.trailingAnchor.constraint(lessThanOrEqualTo: controller.view.trailingAnchor, constant: -32.0)
        ])
        window.rootViewController = controller
        window.isHidden = false
        self.window = window
    }
}
