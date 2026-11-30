// MARK: VadoGram — from AyuGram iOS by mapix (GPL-2.0), used by JS plugins
import Foundation
import Postbox
import SwiftSignalKit

public extension TelegramEngine {
    /// Texts of messages this account sent, newest first, from the top `chats` chats (no channels or bots),
    /// at most `perChat` per chat, from what is stored on this device (no network request).
    func ayuGramOwnRecentTexts(chats: Int, perChat: Int) -> Signal<[String], NoError> {
        return self.account.postbox.transaction { transaction -> [String] in
            var result: [String] = []
            for rendered in transaction.getTopChatListEntries(groupId: .root, count: chats) {
                if let channel = rendered.peer as? TelegramChannel, case .broadcast = channel.info {
                    continue
                }
                if let user = rendered.peer as? TelegramUser, user.botInfo != nil {
                    continue
                }
                var found = 0
                var scanned = 0
                transaction.withAllMessages(peerId: rendered.peerId, namespace: Namespaces.Message.Cloud, reversed: true, { message in
                    scanned += 1
                    if !message.flags.contains(.Incoming) && message.forwardInfo == nil && !message.text.isEmpty && message.author?.id == self.account.peerId {
                        result.append(message.text)
                        found += 1
                    }
                    return found < perChat && scanned < perChat * 8
                })
            }
            return result
        }
    }

    /// The newest `limit` messages of a chat that are stored on this device (no network request).
    func ayuGramRecentMessages(peerId: EnginePeer.Id, limit: Int) -> Signal<[EngineMessage], NoError> {
        return self.account.postbox.transaction { transaction -> [EngineMessage] in
            var messages: [Message] = []
            for namespace in [Namespaces.Message.Cloud, Namespaces.Message.Local, Namespaces.Message.SecretIncoming] {
                var count = 0
                transaction.withAllMessages(peerId: peerId, namespace: namespace, reversed: true, { message in
                    messages.append(message)
                    count += 1
                    return count < limit
                })
            }
            messages.sort(by: { $0.index < $1.index })
            return Array(messages.suffix(limit)).map(EngineMessage.init)
        }
    }
}
