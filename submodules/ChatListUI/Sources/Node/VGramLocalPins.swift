// MARK: VGram — pin as many chats as you like: past Telegram's pinned chat limit a chat is pinned on this phone only,
// right under the chats Telegram pinned (from BananaGram's "Pin Beyond the Limit", GPL). Other devices don't see it.
import Foundation
import TelegramCore
import SwiftSignalKit
import AccountContext

private let vgLocalPinsChanged = Notification.Name("vadogram.localPinsChanged")

private func vgLocalPinsKey(_ engine: TelegramEngine) -> String {
    return "vadogram.localPins.\(engine.account.peerId.toInt64())"
}

func vgPinBeyondLimitEnabled() -> Bool {
    return (UserDefaults.standard.object(forKey: "vadogram.pinBeyondLimit") as? Bool) ?? true
}

func vgLocalPinnedChatIdsNow(engine: TelegramEngine) -> [EnginePeer.Id] {
    let values = UserDefaults.standard.array(forKey: vgLocalPinsKey(engine)) as? [NSNumber] ?? []
    return values.map { EnginePeer.Id($0.int64Value) }
}

func vgLocalPinnedChatIds(engine: TelegramEngine) -> Signal<[EnginePeer.Id], NoError> {
    return Signal { subscriber in
        subscriber.putNext(vgLocalPinnedChatIdsNow(engine: engine))
        let observer = NotificationCenter.default.addObserver(forName: vgLocalPinsChanged, object: nil, queue: .main, using: { _ in
            subscriber.putNext(vgLocalPinnedChatIdsNow(engine: engine))
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    |> distinctUntilChanged
}

func vgUpdateLocalPinnedChatIds(engine: TelegramEngine, _ f: ([EnginePeer.Id]) -> [EnginePeer.Id]) {
    let updated = f(vgLocalPinnedChatIdsNow(engine: engine))
    UserDefaults.standard.set(updated.map { NSNumber(value: $0.toInt64()) }, forKey: vgLocalPinsKey(engine))
    DispatchQueue.main.async {
        NotificationCenter.default.post(name: vgLocalPinsChanged, object: nil)
    }
}

/// The chats pinned on this phone, in their stored order. A chat moved to the archive loses its local pin.
func vgLocalPinnedChatListItems(context: AccountContext) -> Signal<[EngineChatList.Item], NoError> {
    let engine = context.engine
    return vgLocalPinnedChatIds(engine: engine)
    |> mapToSignal { peerIds -> Signal<[EngineChatList.Item], NoError> in
        if !vgPinBeyondLimitEnabled() || peerIds.isEmpty {
            return .single([])
        }
        return combineLatest(
            engine.data.subscribe(EngineDataMap(peerIds.map(TelegramEngine.EngineData.Item.Messages.ChatListGroup.init(id:)))),
            engine.messages.vgChatListItems(pinnedPeerIds: peerIds)
        )
        |> map { groups, pinnedItems -> [EngineChatList.Item] in
            let archivedPeerIds = Set(peerIds.filter { peerId in
                if case .archive? = groups[peerId] ?? nil {
                    return true
                }
                return false
            })
            if !archivedPeerIds.isEmpty {
                vgUpdateLocalPinnedChatIds(engine: engine, { current in
                    return current.filter { !archivedPeerIds.contains($0) }
                })
            }
            let removedPeerIds = Set(peerIds.filter { peerId in
                if case .root? = groups[peerId] ?? nil {
                    return false
                }
                return true
            })
            return pinnedItems.filter { item in
                if case let .chatList(peerId) = item.id {
                    return !removedPeerIds.contains(peerId)
                }
                return false
            }
        }
    }
}

/// Lists the chats pinned on this phone right under the server pins; a chat the server pinned as well is listed once.
func vgChatListNodeViewUpdateWithLocalPins(update: ChatListNodeViewUpdate, localPinnedItems: Signal<[EngineChatList.Item], NoError>) -> Signal<ChatListNodeViewUpdate, NoError> {
    var isFirst = true
    return localPinnedItems
    |> map { localPinnedItems -> ChatListNodeViewUpdate in
        let type: EngineViewUpdateType
        let scrollPosition: ChatListNodeViewScrollPosition?
        if isFirst {
            isFirst = false
            type = update.type
            scrollPosition = update.scrollPosition
        } else {
            type = .Generic
            scrollPosition = nil
        }
        if localPinnedItems.isEmpty || update.list.hasLater {
            return ChatListNodeViewUpdate(list: update.list, type: type, scrollPosition: scrollPosition)
        }
        var serverPinnedPeerIds = Set<EnginePeer.Id>()
        var nextPinningIndex: UInt16 = 0
        for item in update.list.items {
            if case let .chatList(index) = item.index, let pinningIndex = index.pinningIndex {
                serverPinnedPeerIds.insert(index.messageIndex.id.peerId)
                nextPinningIndex = max(nextPinningIndex, pinningIndex + 1)
            }
        }
        var items: [EngineChatList.Item] = []
        var localPinnedPeerIds = Set<EnginePeer.Id>()
        for item in localPinnedItems.sorted(by: { $0.index > $1.index }) {
            guard case let .chatList(index) = item.index, !serverPinnedPeerIds.contains(index.messageIndex.id.peerId) else {
                continue
            }
            localPinnedPeerIds.insert(index.messageIndex.id.peerId)
            items.append(item.vgWithUpdatedIndex(.chatList(EngineChatList.Item.Index.ChatList(pinningIndex: nextPinningIndex, messageIndex: index.messageIndex))))
            nextPinningIndex += 1
        }
        for item in update.list.items {
            if case let .chatList(index) = item.index, localPinnedPeerIds.contains(index.messageIndex.id.peerId) {
                continue
            }
            items.append(item)
        }
        items.sort(by: { $0.index < $1.index })
        let list = EngineChatList(items: items, groupItems: update.list.groupItems, additionalItems: update.list.additionalItems, hasEarlier: update.list.hasEarlier, hasLater: update.list.hasLater, isLoading: update.list.isLoading)
        return ChatListNodeViewUpdate(list: list, type: type, scrollPosition: scrollPosition)
    }
}

/// Pin/Unpin of a chat in All Chats: a chat Telegram won't pin (the limit is reached) is pinned on this phone
/// instead, and a chat pinned on this phone is unpinned here. Folders and everything else go to Telegram as before.
func vgToggleChatListItemPinned(context: AccountContext, location: TogglePeerChatPinnedLocation, itemId: EngineChatList.PinnedItem.Id) -> Signal<TogglePeerChatPinnedResult, NoError> {
    let engine = context.engine
    guard vgPinBeyondLimitEnabled(), case .group(.root) = location, case let .peer(peerId) = itemId else {
        return engine.peers.toggleItemPinned(location: location, itemId: itemId)
    }
    let localPinnedPeerIds = vgLocalPinnedChatIdsNow(engine: engine)
    return engine.peers.getPinnedItemIds(location: location)
    |> take(1)
    |> mapToSignal { serverPinnedItemIds -> Signal<TogglePeerChatPinnedResult, NoError> in
        if localPinnedPeerIds.contains(peerId) && !serverPinnedItemIds.contains(itemId) {
            vgUpdateLocalPinnedChatIds(engine: engine, { current in
                return current.filter { $0 != peerId }
            })
            return .single(.done)
        }
        return engine.peers.toggleItemPinned(location: location, itemId: itemId)
        |> map { result -> TogglePeerChatPinnedResult in
            switch result {
            case .done:
                if localPinnedPeerIds.contains(peerId) {
                    vgUpdateLocalPinnedChatIds(engine: engine, { current in
                        return current.filter { $0 != peerId }
                    })
                }
                return .done
            case .limitExceeded:
                vgUpdateLocalPinnedChatIds(engine: engine, { current in
                    return [peerId] + current.filter { $0 != peerId }
                })
                return .done
            }
        }
    }
}
