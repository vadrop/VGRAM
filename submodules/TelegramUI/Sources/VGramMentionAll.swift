// MARK: VGRAM — item 259: «@all» / «@все» in a group. The message goes as typed, and right after it the group's members
// are tagged in messages of their own (a name each, tapping opens the person), so everyone in the group is notified.
// Only in groups, only when the message has the word itself. Bots, deleted accounts and you are left out.
import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext

private let vgMentionAllPattern = try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}_@])@(all|все)(?![\\p{L}\\p{N}_])", options: [.caseInsensitive])

/// Does the text call everyone («@all» or «@все» as a word of its own)?
func vgTextMentionsAll(_ text: String) -> Bool {
    guard let pattern = vgMentionAllPattern, text.contains("@") else {
        return false
    }
    return pattern.firstMatch(in: text, options: [], range: NSRange(location: 0, length: (text as NSString).length)) != nil
}

/// The members to tag: everyone the group shows this phone, at most 1000.
private func vgGroupMembers(context: AccountContext, peerId: EnginePeer.Id) -> Signal<[EnginePeer], NoError> {
    if peerId.namespace == Namespaces.Peer.CloudGroup {
        return context.engine.peers.fetchAndUpdateCachedPeerData(peerId: peerId)
        |> mapToSignal { _ -> Signal<[EnginePeer], NoError> in
            return context.engine.data.get(TelegramEngine.EngineData.Item.Peer.LegacyGroupParticipants(id: peerId))
            |> mapToSignal { participants -> Signal<[EnginePeer], NoError> in
                let ids = participants.knownValue?.map { $0.peerId } ?? []
                return context.engine.data.get(EngineDataList(ids.map { TelegramEngine.EngineData.Item.Peer.Peer(id: $0) }))
                |> map { peers -> [EnginePeer] in
                    return peers.compactMap { $0 }
                }
            }
        }
    }
    func page(_ offset: Int32, _ collected: [EnginePeer]) -> Signal<[EnginePeer], NoError> {
        return context.engine.peers.channelMembers(peerId: peerId, category: .recent(.all), offset: offset, limit: 200, hash: 0)
        |> mapToSignal { participants -> Signal<[EnginePeer], NoError> in
            let peers = (participants ?? []).map { $0.peer }
            let all = collected + peers
            if peers.count < 200 || all.count >= 1000 {
                return .single(all)
            }
            return page(offset + Int32(peers.count), all)
        }
    }
    return page(0, [])
}

/// After a sent message that calls everyone: tags the group's members, 25 to a message.
func vgMentionAll(context: AccountContext, peerId: EnginePeer.Id, threadId: Int64?, text: String, ru: Bool) {
    guard vgTextMentionsAll(text) else {
        return
    }
    let accountPeerId = context.account.peerId
    let _ = (vgGroupMembers(context: context, peerId: peerId)
    |> take(1)
    |> deliverOnMainQueue).start(next: { peers in
        var seen = Set<EnginePeer.Id>()
        var people: [(EnginePeer.Id, String)] = []
        for peer in peers {
            guard case let .user(user) = peer, peer.id != accountPeerId, user.botInfo == nil, user.firstName != nil || user.lastName != nil, !seen.contains(peer.id) else {
                continue
            }
            seen.insert(peer.id)
            var name = peer.compactDisplayTitle.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty {
                name = ru ? "участник" : "member"
            }
            people.append((peer.id, name))
        }
        guard !people.isEmpty else {
            return
        }
        var messages: [EnqueueMessage] = []
        var index = 0
        while index < people.count {
            let chunk = people[index ..< min(people.count, index + 25)]
            index += 25
            var messageText = ""
            var entities: [MessageTextEntity] = []
            for (peerId, name) in chunk {
                if !messageText.isEmpty {
                    messageText += ", "
                }
                let start = (messageText as NSString).length
                messageText += name
                entities.append(MessageTextEntity(range: start ..< (messageText as NSString).length, type: .TextMention(peerId: peerId)))
            }
            messages.append(.message(text: messageText, attributes: [TextEntitiesMessageAttribute(entities: entities)], inlineStickers: [:], mediaReference: nil, threadId: threadId, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: []))
        }
        let _ = enqueueMessages(account: context.account, peerId: peerId, messages: messages).start()
    })
}
