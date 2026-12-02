import Foundation
import UIKit
import Display
import Postbox
import SwiftSignalKit
import TelegramCore
import AccountContext
import UndoUI
import SGSimpleSettings

// MARK: VGRAM — three quick taps on a message delete it (idea from AorusGram).
// Own messages go for everyone, other people's for you only. The undo toast holds the delete for three seconds.
final class VGTripleTapRecognizerDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        return true
    }
}

func vgTripleTapDeleteIsEnabled() -> Bool {
    return VadoGramSettings.tripleTapDelete
}

func vgTripleTapDelete(context: AccountContext, message: Message, present: (ViewController) -> Void) {
    let messageId = message.id
    let forEveryone = !message.effectivelyIncoming(context.account.peerId)
    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let isRu = presentationData.strings.baseLanguageCode == "ru"
    var finished = false
    let commit: () -> Void = {
        if finished {
            return
        }
        finished = true
        let _ = context.engine.messages.deleteMessagesInteractively(messageIds: [messageId], type: forEveryone ? .forEveryone : .forLocalPeer).startStandalone()
    }
    let text = isRu ? "Сообщение будет удалено" : "The message will be deleted"
    let undoText = isRu ? "Отменить" : "Undo"
    present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: 3.0, customUndoText: undoText), elevatedLayout: false, action: { action in
        switch action {
        case .undo:
            finished = true
        case .commit:
            commit()
        case .info:
            break
        }
        return true
    }))
}
