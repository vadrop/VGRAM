// MARK: VGram — a light tap of the Taptic Engine on send and on reactions (Appearance → Haptics). Off by default.
import Foundation
import UIKit

enum VGHapticKind {
    case send
    case reaction
}

private let vgSendHaptic = UIImpactFeedbackGenerator(style: .light)
private let vgReactionHaptic = UIImpactFeedbackGenerator(style: .medium)

func vgHapticTap(_ kind: VGHapticKind) {
    guard UserDefaults.standard.bool(forKey: "vadogram.haptics") else {
        return
    }
    switch kind {
    case .send:
        vgSendHaptic.impactOccurred()
    case .reaction:
        vgReactionHaptic.impactOccurred()
    }
}
