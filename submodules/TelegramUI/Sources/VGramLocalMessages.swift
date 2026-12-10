// MARK: VGRAM — 301 / 317: messages that live only on this device. Hidden messages come back from the chat's ⋯ menu;
// an imported export puts its deleted messages back into the open chat, at their dates. Nothing is sent.
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import UndoUI

private let vgImportedDeletedKey = "vadogram.importedDeletedMessages"

extension ChatControllerImpl {
    func vgLocalToast(_ text: String) {
        self.present(UndoOverlayController(presentationData: self.presentationData, content: .info(title: nil, text: text, timeout: 3.0, customUndoText: nil), elevatedLayout: false, action: { _ in return false }), in: .current)
    }

    func vgShowHiddenMessages(peerId: EnginePeer.Id) {
        let ids = vgHiddenMessageIds(peerId: peerId)
        guard !ids.isEmpty else {
            return
        }
        let ru = self.presentationData.strings.baseLanguageCode == "ru"
        let _ = (self.context.engine.messages.vgSetMessagesHiddenLocally(ids: ids, hidden: false)
        |> deliverOnMainQueue).startStandalone(completed: { [weak self] in
            self?.vgLocalToast(ru ? "Скрытые сообщения снова видны: \(ids.count)" : "Hidden messages are back: \(ids.count)")
        })
    }

    func vgImportIntoChat(peerId: EnginePeer.Id) {
        let ru = self.presentationData.strings.baseLanguageCode == "ru"
        let context = self.context
        let threadId = self.chatLocation.threadId
        let isUser = peerId.namespace == Namespaces.Peer.CloudUser
        VGChatImportPicker.present(presentationData: self.presentationData, host: self, onChat: { [weak self] chat in
            var seen = Set(UserDefaults.standard.stringArray(forKey: vgImportedDeletedKey) ?? [])
            var drafts: [VGLocalMessageDraft] = []
            var skippedDates = 0
            for message in chat.messages where message.isDeleted && !message.text.isEmpty {
                guard let timestamp = vgImportedMessageTimestamp(message.date) else {
                    skippedDates += 1
                    continue
                }
                let key = "\(peerId.toInt64())|\(timestamp)|\(message.isOwn ? 1 : 0)|\(message.text.prefix(200))"
                if seen.contains(key) {
                    continue
                }
                seen.insert(key)
                var text = message.text
                if !isUser && !message.isOwn && !message.author.isEmpty {
                    text = message.author + ": " + text
                }
                drafts.append(VGLocalMessageDraft(authorId: message.isOwn ? context.account.peerId : (isUser ? peerId : nil), incoming: !message.isOwn, text: text, timestamp: timestamp, markedDeleted: true))
            }
            guard !drafts.isEmpty else {
                self?.vgLocalToast(ru ? "В файле нет удалённых сообщений, которых ещё нет в этом чате" : "The file has no deleted messages that aren't in this chat yet")
                return
            }
            UserDefaults.standard.set(Array(seen), forKey: vgImportedDeletedKey)
            let count = drafts.count
            let _ = (context.engine.messages.vgAddMessagesLocally(peerId: peerId, threadId: threadId, drafts: drafts)
            |> deliverOnMainQueue).startStandalone(completed: {
                var text = ru ? "Удалённые сообщения встали на свои места: \(count). Они есть только на этом телефоне." : "Deleted messages are back in their places: \(count). They exist only on this phone."
                if skippedDates > 0 {
                    text += ru ? " Без даты пропущено: \(skippedDates)." : " Skipped without a date: \(skippedDates)."
                }
                self?.vgLocalToast(text)
            })
        })
    }
}
