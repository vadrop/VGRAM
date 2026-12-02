import Foundation
import Postbox
import SwiftSignalKit

// MARK: VGRAM — "Лента": the unread posts of every channel in the chat list (and, if asked, unread messages of
// chats and groups), newest first, gathered from what is already on the phone. Nothing is marked as read.
public extension TelegramEngine.Messages {
    func vgUnreadFeedMessageIds(includeChats: Bool, perChat: Int = 30, total: Int = 400) -> Signal<[EngineMessage.Id], NoError> {
        return self.account.postbox.transaction { transaction -> [EngineMessage.Id] in
            let peers = transaction.getChatListPeers(groupId: .root, filterPredicate: nil, additionalFilter: { peer in
                if let channel = peer as? TelegramChannel {
                    if case .broadcast = channel.info {
                        return true
                    }
                    return includeChats
                }
                return includeChats && (peer is TelegramUser || peer is TelegramGroup)
            })
            var collected: [Message] = []
            for peer in peers {
                guard let readState = transaction.getCombinedPeerReadState(peer.id), readState.count > 0 else {
                    continue
                }
                var taken = 0
                transaction.scanTopMessages(peerId: peer.id, namespace: Namespaces.Message.Cloud, limit: perChat, { message in
                    if readState.isIncomingMessageIndexRead(message.index) {
                        return false
                    }
                    if !message.flags.contains(.Incoming) && !(peer is TelegramChannel) {
                        return true
                    }
                    collected.append(message)
                    taken += 1
                    return taken < perChat
                })
            }
            collected.sort(by: { $0.timestamp > $1.timestamp })
            return Array(collected.prefix(total)).map { $0.id }
        }
    }
}
