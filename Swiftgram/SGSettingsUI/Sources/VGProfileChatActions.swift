import Foundation
import UIKit
import Display
import AccountContext
import ContextUI
import TelegramCore
import TelegramPresentationData
import SwiftSignalKit
import SGSimpleSettings
import UndoUI

/// Menu visibility is separate from recording preferences and from the in-chat
/// deleted-bubble exception. A profile isn't proof of access to a protected chat.
public func vgProfileCanOpenDeletedChat(context: AccountContext, peer: EnginePeer) -> Bool {
    guard !VadoGramSettings.hideModButton, peer.id != context.account.peerId else { return false }
    switch peer {
    case .user, .legacyGroup, .channel:
        break
    default:
        return false
    }
    let owner = context.account.peerId.toInt64()
    let id = peer.id.toInt64()
    if VadoGramSettings.hiddenChats(accountPeerId: owner).contains(id) { return false }
    let locked = UserDefaults.standard.array(forKey: "vadogram.chatLock.\(owner)") as? [NSNumber] ?? []
    return !locked.contains { $0.int64Value == id }
}

public func vgOpenProfileDeletedChat(context: AccountContext, peer: EnginePeer, controller: ViewController) {
    guard controller.viewIfLoaded?.window != nil, vgProfileCanOpenDeletedChat(context: context, peer: peer) else { return }
    // A controller may still be attached while the primary account is switching.
    let _ = (context.sharedContext.activeAccountContexts |> take(1) |> deliverOnMainQueue).startStandalone(next: { [weak controller] active in
        guard active.primary?.account.id == context.account.id, let controller,
              controller.viewIfLoaded?.window != nil, vgProfileCanOpenDeletedChat(context: context, peer: peer) else { return }
        controller.push(vgJournalChatController(context: context, peerId: peer.id, title: peer.debugDisplayTitle, deletedOnly: true))
    })
}

/// Both profile versions use the same actions. Inject the existing chat-list
/// mutation; SGSettingsUI does not depend on ChatListUI.
public func vgProfileChatMenuItems(
    context: AccountContext,
    peer: EnginePeer,
    controller: ViewController,
    hide: @escaping (AccountContext, EnginePeer.Id, @escaping (Bool) -> Void) -> Void
) -> [ContextMenuItem] {
    guard vgProfileCanOpenDeletedChat(context: context, peer: peer) else { return [] }
    let ru = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode.hasPrefix("ru") }
    func item(_ title: String, _ symbol: String, _ perform: @escaping (ViewController) -> Void) -> ContextMenuItem {
        return .action(ContextMenuActionItem(text: title, icon: { theme in
            generateTintedImage(image: UIImage(systemName: symbol), color: theme.contextMenu.primaryColor)
        }, action: { [weak controller] menu, finish in
            let afterDismiss = { [weak controller] in
                guard let controller, controller.viewIfLoaded?.window != nil,
                      vgProfileCanOpenDeletedChat(context: context, peer: peer) else { return }
                perform(controller)
            }
            if let menu {
                menu.dismiss(result: .dismissWithoutContent, completion: afterDismiss)
            } else {
                finish(.dismissWithoutContent)
                afterDismiss()
            }
        }))
    }
    var items: [ContextMenuItem] = []
    if VadoGramSettings.hiddenChatsEnabled {
        items.append(item(ru ? "Скрыть чат" : "Hide chat", "eye.slash") { controller in
            guard VadoGramSettings.hiddenChatsEnabled else { return }
            hide(context, peer.id) { [weak controller] succeeded in
                guard let controller, controller.viewIfLoaded?.window != nil, !VadoGramSettings.hideModButton else { return }
                let message: String
                if succeeded {
                    message = ru ? "Чат скрыт. Он в меню VGRAM → Чаты → Скрытые чаты." : "Chat hidden. Find it in VGRAM → Chats → Hidden chats."
                } else {
                    message = ru ? "Не удалось скрыть этот чат. Проверь, есть ли он в списке чатов." : "Could not hide this chat. Check that it is in your chat list."
                }
                let presentation = context.sharedContext.currentPresentationData.with { $0 }
                controller.present(UndoOverlayController(presentationData: presentation, content: .info(title: nil, text: message, timeout: 3.5, customUndoText: nil), elevatedLayout: false, action: { _ in false }), in: .current)
            }
        })
    }
    items.append(item(ru ? "Посмотреть удалённые сообщения" : "View deleted messages", "clock.arrow.circlepath") { controller in
        vgOpenProfileDeletedChat(context: context, peer: peer, controller: controller)
    })
    return items
}
