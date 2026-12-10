import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi
import MtProtoKit
import SGSimpleSettings // MARK: VGRAM

func _internal_removePeerChat(account: Account, peerId: PeerId, reportChatSpam: Bool, deleteGloballyIfPossible: Bool = false) -> Signal<Void, NoError> {
    return account.postbox.transaction { transaction -> Void in
        _internal_removePeerChat(account: account, transaction: transaction, mediaBox: account.postbox.mediaBox, peerId: peerId, reportChatSpam: reportChatSpam, deleteGloballyIfPossible: deleteGloballyIfPossible)
    }
}

func _internal_terminateSecretChat(transaction: Transaction, peerId: PeerId, requestRemoteHistoryRemoval: Bool) {
    if let state = transaction.getPeerChatState(peerId) as? SecretChatState, state.embeddedState != .terminated {
        let updatedState = addSecretChatOutgoingOperation(transaction: transaction, peerId: peerId, operation: SecretChatOutgoingOperationContents.terminate(reportSpam: false, requestRemoteHistoryRemoval: requestRemoteHistoryRemoval), state: state).withUpdatedEmbeddedState(.terminated)
        if updatedState != state {
            transaction.setPeerChatState(peerId, state: updatedState)
            if let peer = transaction.getPeer(peerId) as? TelegramSecretChat {
                updatePeersCustom(transaction: transaction, peers: [peer.withUpdatedEmbeddedState(updatedState.embeddedState.peerState)], update: { _, updated in
                    return updated
                })
            }
        }
    }
}

func _internal_removePeerChat(account: Account, transaction: Transaction, mediaBox: MediaBox, peerId: PeerId, reportChatSpam: Bool, deleteGloballyIfPossible: Bool) {
    if let _ = transaction.getPeerChatInterfaceState(peerId) {
        transaction.setPeerChatInterfaceState(peerId, state: nil)
    }
    _internal_updateChatListFiltersInteractively(transaction: transaction, { filters in
        var updatedFilters: [ChatListFilter] = []
        for i in 0 ..< filters.count {
            let filter = filters[i]
            if case let .filter(id, title, emoticon, data) = filter {
                var updatedData = data
                if updatedData.includePeers.peers.contains(peerId) {
                    updatedData.includePeers.setPeers(data.includePeers.peers.filter { $0 != peerId })
                }
                if updatedData.excludePeers.contains(peerId) {
                    updatedData.excludePeers = data.excludePeers.filter { $0 != peerId }
                }
                updatedFilters.append(.filter(id: id, title: title, emoticon: emoticon, data: updatedData))
            } else {
                updatedFilters.append(filter)
            }
        }
        return updatedFilters
    })
    if peerId.namespace == Namespaces.Peer.SecretChat {
        if let state = transaction.getPeerChatState(peerId) as? SecretChatState, state.embeddedState != .terminated {
            let updatedState = addSecretChatOutgoingOperation(transaction: transaction, peerId: peerId, operation: SecretChatOutgoingOperationContents.terminate(reportSpam: reportChatSpam, requestRemoteHistoryRemoval: deleteGloballyIfPossible), state: state).withUpdatedEmbeddedState(.terminated)
            if updatedState != state {
                transaction.setPeerChatState(peerId, state: updatedState)
                if let peer = transaction.getPeer(peerId) as? TelegramSecretChat {
                    updatePeersCustom(transaction: transaction, peers: [peer.withUpdatedEmbeddedState(updatedState.embeddedState.peerState)], update: { _, updated in
                        return updated
                    })
                }
            }
        }
        _internal_clearHistory(transaction: transaction, mediaBox: mediaBox, peerId: peerId, threadId: nil, namespaces: .all)
        transaction.updatePeerChatListInclusion(peerId, inclusion: .notIncluded)
        transaction.removeOrderedItemListItem(collectionId: Namespaces.OrderedItemList.RecentlySearchedPeerIds, itemId: RecentPeerItemId(peerId).rawValue)
    } else if vgKeepsDeletedChat(transaction: transaction, peerId: peerId, reportChatSpam: reportChatSpam) {
        // MARK: VGRAM — a private chat or a group you delete (for you or for both) stays on this phone: Telegram deletes
        // it on its side, and here the whole conversation is kept with every message marked as deleted, like the kept
        // deleted messages. Deleting the kept chat again removes it for good.
        var ids: [MessageId] = []
        transaction.withAllMessages(peerId: peerId, namespace: Namespaces.Message.Cloud) { message -> Bool in
            if !message.media.contains(where: { $0 is TelegramMediaAction }) {
                ids.append(message.id)
            }
            return true
        }
        sgMarkMessagesAsDeleted(transaction: transaction, ids: ids)
        vgSetKeptDeletedChat(peerId, kept: true)
        cloudChatAddRemoveChatOperation(transaction: transaction, peerId: peerId, reportChatSpam: reportChatSpam, deleteGloballyIfPossible: deleteGloballyIfPossible)
    } else {
        vgSetKeptDeletedChat(peerId, kept: false)
        // MARK: VGRAM — the chat's messages go into the «Удалённые» journal before the chat goes (item 202)
        vgLogWholeChatBeforeRemoval(transaction: transaction, peerId: peerId)
        cloudChatAddRemoveChatOperation(transaction: transaction, peerId: peerId, reportChatSpam: reportChatSpam, deleteGloballyIfPossible: deleteGloballyIfPossible)
        if peerId.namespace == Namespaces.Peer.CloudUser  {
            transaction.updatePeerChatListInclusion(peerId, inclusion: .notIncluded)
            _internal_clearHistory(transaction: transaction, mediaBox: mediaBox, peerId: peerId, threadId: nil, namespaces: .all)
        } else if peerId.namespace == Namespaces.Peer.CloudGroup {
            transaction.updatePeerChatListInclusion(peerId, inclusion: .notIncluded)
            _internal_clearHistory(transaction: transaction, mediaBox: mediaBox, peerId: peerId, threadId: nil, namespaces: .all)
        } else {
            transaction.updatePeerChatListInclusion(peerId, inclusion: .notIncluded)
        }
    }
    transaction.removeOrderedItemListItem(collectionId: Namespaces.OrderedItemList.RecentlySearchedPeerIds, itemId: RecentPeerItemId(peerId).rawValue)
    
    if peerId.namespace == Namespaces.Peer.CloudChannel {
        // Leaving takes the channel out of News (Remove from News leaves a light join). Stored now: the leave is only
        // queued here, and its updates may not carry the channel at all.
        _internal_storeLocalInNews(transaction: transaction, accountPeerId: account.peerId, channelId: peerId, isInNews: false)
        transaction.clearItemCacheCollection(collectionId: Namespaces.CachedItemCollection.cachedGroupCallDisplayAsPeers)
    }
}

func _internal_getFutureCreatorAfterLeave(account: Account, peerId: EnginePeer.Id) -> Signal<EnginePeer?, NoError> {
    return account.postbox.transaction { transaction in
        return transaction.getPeer(peerId).flatMap(apiInputPeer)
    }
    |> mapToSignal { peer in
        guard let peer else {
            return .single(nil)
        }
        return account.network.request(Api.functions.messages.getFutureChatCreatorAfterLeave(peer: peer))
        |> map(Optional.init)
        |> `catch` { _ in
            return .single(nil)
        }
        |> map { user in
            return user.flatMap { TelegramUser(user: $0) }.map(EnginePeer.init)
        }
    }
}


// MARK: VGRAM — chats deleted by you but kept on this phone (their ids, so Telegram's own clean-up after the deletion
// leaves them, and a second delete removes them for good)
private let vgKeptDeletedChatsKey = "vadogram.keptDeletedChats"

public func vgIsKeptDeletedChat(_ peerId: PeerId) -> Bool {
    let ids = UserDefaults.standard.array(forKey: vgKeptDeletedChatsKey) as? [NSNumber] ?? []
    return ids.contains(where: { $0.int64Value == peerId.toInt64() })
}

func vgSetKeptDeletedChat(_ peerId: PeerId, kept: Bool) {
    var ids = UserDefaults.standard.array(forKey: vgKeptDeletedChatsKey) as? [NSNumber] ?? []
    ids.removeAll(where: { $0.int64Value == peerId.toInt64() })
    if kept {
        ids.append(NSNumber(value: peerId.toInt64()))
    }
    UserDefaults.standard.set(ids, forKey: vgKeptDeletedChatsKey)
}

private func vgKeepsDeletedChat(transaction: Transaction, peerId: PeerId, reportChatSpam: Bool) -> Bool {
    guard !reportChatSpam, peerId.namespace == Namespaces.Peer.CloudUser || peerId.namespace == Namespaces.Peer.CloudGroup else {
        return false
    }
    guard SGSimpleSettings.shared.keepDeletedMessages, (UserDefaults.standard.object(forKey: "vadogram.keepOwnDeleted") as? Bool) ?? true, (UserDefaults.standard.object(forKey: "vadogram.keepDeletedChatsOnDelete") as? Bool) ?? true else {
        return false
    }
    // Deleted again with nothing new in it (every message already kept as deleted): it goes for good
    var hasLiveMessage = false
    transaction.withAllMessages(peerId: peerId, namespace: Namespaces.Message.Cloud) { message -> Bool in
        if !message.attributes.contains(where: { $0 is SGDeletedMessageAttribute }) && !message.media.contains(where: { $0 is TelegramMediaAction }) {
            hasLiveMessage = true
            return false
        }
        return true
    }
    return hasLiveMessage
}
