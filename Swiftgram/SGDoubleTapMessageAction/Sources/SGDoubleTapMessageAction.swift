import Foundation
import UIKit
import SGSimpleSettings
import Postbox
import TelegramCore


func sgDoubleTapMessageAction(incoming: Bool, message: Message) -> String {
    if incoming {
        return SGSimpleSettings.MessageDoubleTapAction.default.rawValue
    } else {
        return SGSimpleSettings.shared.messageDoubleTapActionOutgoing
    }
}

func sgHandleDoubleTapMessageAction(incoming: Bool, message: Message, editAction: () -> Void, defaultAction: () -> Void) {
    // MARK: VGram — double tap copies the message text (idea from AorusGram)
    if UserDefaults.standard.bool(forKey: "vadogram.doubleTapCopy"), !message.text.isEmpty {
        UIPasteboard.general.string = message.text
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        return
    }
    switch sgDoubleTapMessageAction(incoming: incoming, message: message) {
    case SGSimpleSettings.MessageDoubleTapAction.none.rawValue:
        break
    case SGSimpleSettings.MessageDoubleTapAction.edit.rawValue:
        editAction()
    default:
        defaultAction()
    }
}
