import Foundation
import UIKit
import SGSimpleSettings

public enum AyuGramHaptics {
    private static var isInstalled = false

    static var isDisabled: Bool {
        return AyuGramSettings.shared.extra.disableHaptics
    }

    public static func install() {
        if AyuGramHaptics.isInstalled {
            return
        }
        AyuGramHaptics.isInstalled = true
        AyuGramHaptics.exchange(UIImpactFeedbackGenerator.self, #selector(UIImpactFeedbackGenerator.impactOccurred as (UIImpactFeedbackGenerator) -> () -> Void), #selector(UIImpactFeedbackGenerator.ayuGram_impactOccurred as (UIImpactFeedbackGenerator) -> () -> Void))
        AyuGramHaptics.exchange(UIImpactFeedbackGenerator.self, #selector(UIImpactFeedbackGenerator.impactOccurred(intensity:)), #selector(UIImpactFeedbackGenerator.ayuGram_impactOccurred(intensity:)))
        AyuGramHaptics.exchange(UINotificationFeedbackGenerator.self, #selector(UINotificationFeedbackGenerator.notificationOccurred(_:)), #selector(UINotificationFeedbackGenerator.ayuGram_notificationOccurred(_:)))
        AyuGramHaptics.exchange(UISelectionFeedbackGenerator.self, #selector(UISelectionFeedbackGenerator.selectionChanged), #selector(UISelectionFeedbackGenerator.ayuGram_selectionChanged))
    }

    private static func exchange(_ cls: AnyClass, _ original: Selector, _ replacement: Selector) {
        guard let originalMethod = class_getInstanceMethod(cls, original), let replacementMethod = class_getInstanceMethod(cls, replacement) else {
            return
        }
        method_exchangeImplementations(originalMethod, replacementMethod)
    }
}

extension UIImpactFeedbackGenerator {
    @objc func ayuGram_impactOccurred() {
        if AyuGramHaptics.isDisabled {
            return
        }
        self.ayuGram_impactOccurred()
    }

    @objc func ayuGram_impactOccurred(intensity: CGFloat) {
        if AyuGramHaptics.isDisabled {
            return
        }
        self.ayuGram_impactOccurred(intensity: intensity)
    }
}

extension UINotificationFeedbackGenerator {
    @objc func ayuGram_notificationOccurred(_ notificationType: UINotificationFeedbackGenerator.FeedbackType) {
        if AyuGramHaptics.isDisabled {
            return
        }
        self.ayuGram_notificationOccurred(notificationType)
    }
}

extension UISelectionFeedbackGenerator {
    @objc func ayuGram_selectionChanged() {
        if AyuGramHaptics.isDisabled {
            return
        }
        self.ayuGram_selectionChanged()
    }
}
