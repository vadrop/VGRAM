// MARK: VGram — pins past Telegram's limit, kept on this phone only (from BananaGram's "Pin Beyond the Limit", GPL).
import Foundation
import Postbox
import SwiftSignalKit

// Postbox keeps the pinned peers of a filtered list in a space of their own. The group spaces it adds beside it are
// pointed at a group no chat is ever in, so they hold neither chats nor holes.
private let vgLocalPinsEmptyGroupId = PeerGroupId(rawValue: Int32.max)

public extension TelegramEngine.Messages {
    /// The chat list rows of `peerIds`, as Postbox would list them if they were pinned, without loading the chat list.
    func vgChatListItems(pinnedPeerIds peerIds: [EnginePeer.Id]) -> Signal<[EngineChatList.Item], NoError> {
        if peerIds.isEmpty {
            return .single([])
        }
        let account = self.account
        let predicate = ChatListFilterPredicate(includePeerIds: Set(), excludePeerIds: Set(), pinnedPeerIds: peerIds, messageCounterKind: nil, includeAdditionalPeerGroupIds: [], include: { _, _, _, _, _ in
            return false
        })
        return account.viewTracker.tailChatListView(groupId: vgLocalPinsEmptyGroupId, filterPredicate: predicate, count: peerIds.count + 1)
        |> map { view, _ -> [EngineChatList.Item] in
            return EngineChatList(view, accountPeerId: account.peerId).items
        }
    }
}

public extension EngineChatList.Item {
    func vgWithUpdatedIndex(_ index: EngineChatList.Item.Index) -> EngineChatList.Item {
        return EngineChatList.Item(id: self.id, index: index, messages: self.messages, readCounters: self.readCounters, isMuted: self.isMuted, draft: self.draft, threadData: self.threadData, renderedPeer: self.renderedPeer, presence: self.presence, hasUnseenMentions: self.hasUnseenMentions, hasUnseenReactions: self.hasUnseenReactions, hasUnseenPollVotes: self.hasUnseenPollVotes, forumTopicData: self.forumTopicData, topForumTopicItems: self.topForumTopicItems, hasFailed: self.hasFailed, isContact: self.isContact, autoremoveTimeout: self.autoremoveTimeout, storyStats: self.storyStats, displayAsTopicList: self.displayAsTopicList, isPremiumRequiredToMessage: self.isPremiumRequiredToMessage, mediaDraftContentType: self.mediaDraftContentType)
    }
}
