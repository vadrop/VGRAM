// MARK: VadoGram — Telegram Web Push subscriptions for notifications through Bark
// (adapted from AyuGram iOS by mapix, GPL-2.0).
import Foundation
import SwiftSignalKit
import Postbox
import MtProtoKit
internal import TelegramApi

public extension TelegramEngine {
    /// Registers a Telegram Web Push subscription (token type 10). Returns nil on success, else the server's error.
    func vadoGramRegisterWebPush(subscription: String) -> Signal<String?, NoError> {
        return self.account.network.request(Api.functions.account.registerDevice(flags: 0, tokenType: 10, token: subscription, appSandbox: .boolFalse, secret: Buffer(data: Data()), otherUids: []))
        |> map { _ -> String? in
            return nil
        }
        |> `catch` { error -> Signal<String?, NoError> in
            return .single(error.errorDescription)
        }
    }

    /// Emits once the server has answered, whatever the answer.
    func vadoGramUnregisterWebPush(subscription: String) -> Signal<Void, NoError> {
        return self.account.network.request(Api.functions.account.unregisterDevice(tokenType: 10, token: subscription, otherUids: []))
        |> `catch` { _ -> Signal<Api.Bool, NoError> in
            return .single(.boolFalse)
        }
        |> map { _ -> Void in
            return Void()
        }
    }
}

// MARK: VGram — a message your notification server saw in a push and then saw deleted while VGram was closed.
public struct VGRelayedDeletedMessage: Equatable {
    public let peerId: EnginePeer.Id
    public let messageId: Int32
    public let authorId: EnginePeer.Id?
    public let text: String
    public let timestamp: Int32

    public init(peerId: EnginePeer.Id, messageId: Int32, authorId: EnginePeer.Id?, text: String, timestamp: Int32) {
        self.peerId = peerId
        self.messageId = messageId
        self.authorId = authorId
        self.text = text
        self.timestamp = timestamp
    }
}

public extension TelegramEngine {
    /// Keeps deleted messages the notification server reported: a message the app already has is marked deleted;
    /// one it never synced is put back from the notification's text and marked deleted. Returns how many were kept.
    func vgKeepRelayedDeletedMessages(_ messages: [VGRelayedDeletedMessage]) -> Signal<Int, NoError> {
        return self.account.postbox.transaction { transaction -> Int in
            var ids: [MessageId] = []
            var added: [StoreMessage] = []
            for item in messages {
                guard item.peerId.namespace != Namespaces.Peer.SecretChat, transaction.getPeer(item.peerId) != nil else {
                    continue
                }
                let id = MessageId(peerId: item.peerId, namespace: Namespaces.Message.Cloud, id: item.messageId)
                if let existing = transaction.getMessage(id) {
                    if !existing.attributes.contains(where: { $0 is SGDeletedMessageAttribute }) {
                        ids.append(id)
                    }
                    continue
                }
                guard !item.text.isEmpty else {
                    continue
                }
                let authorId = item.authorId ?? (item.peerId.namespace == Namespaces.Peer.CloudUser ? item.peerId : nil)
                added.append(StoreMessage(id: .Id(id), customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: item.timestamp, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: authorId, text: String(item.text.prefix(4096)), attributes: [], media: []))
                ids.append(id)
            }
            if !added.isEmpty {
                let _ = transaction.addMessages(added, location: .Random)
            }
            sgMarkMessagesAsDeleted(transaction: transaction, ids: ids)
            return ids.count
        }
    }
}
