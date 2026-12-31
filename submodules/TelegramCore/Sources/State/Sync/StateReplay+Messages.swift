import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi
import MtProtoKit
import EncryptionProvider
import SGSimpleSettings

/// Messages: added (to a history, scheduled, quick replies), edited and deleted, and ephemeral replacements; what hangs
/// off a message: polls, media and web pages, pins, views, reactions, transcriptions, extended media; drafts and
/// delivery reports.
extension ReplayContext {
    func applyAddMessages(_ messages: [StoreMessage], _ location: AddMessagesLocation) {
        let atTheTop = location == .UpperHistoryBlock || location == .InOrder
        if atTheTop {
            for message in messages {
                if case let .Id(id) = message.id {
                    if let threadId = message.threadId {
                        for media in message.media {
                            if let action = media as? TelegramMediaAction {
                                switch action.action {
                                case .topicCreated:
                                    transaction.removeHole(peerId: id.peerId, threadId: threadId, namespace: Namespaces.Message.Cloud, space: .everywhere, range: 1 ... id.id)
                                case let .topicEdited(components):
                                    self.applyEditForumTopic(id.peerId, threadId, components)
                                default:
                                    break
                                }
                            }
                        }

                        if id.peerId.namespace == Namespaces.Peer.CloudChannel {
                            if !transaction.messageExists(id: id) {
                                addMessageThreadStatsDifference(threadKey: MessageThreadKey(peerId: message.id.peerId, threadId: threadId), remove: 0, addedMessagePeer: message.authorId, addedMessageId: id, isOutgoing: !message.flags.contains(.Incoming))
                            }
                        }

                        if message.flags.contains(.Incoming) {
                            if var data = transaction.getMessageHistoryThreadInfo(peerId: id.peerId, threadId: threadId)?.data.get(MessageHistoryThreadData.self) {
                                var combinedMaxIncomingReadId = data.maxIncomingReadId
                                if let maxId = readInboxCloudMessageIds[id.peerId] {
                                    combinedMaxIncomingReadId = max(combinedMaxIncomingReadId, maxId)
                                } else if let groupReadState = transaction.getCombinedPeerReadState(id.peerId), let state = groupReadState.states.first(where: { $0.0 == Namespaces.Message.Cloud })?.1, case let .idBased(maxIncomingReadId, _, _, _, _) = state {
                                    combinedMaxIncomingReadId = max(combinedMaxIncomingReadId, maxIncomingReadId)
                                }

                                if combinedMaxIncomingReadId != 0 && id.id >= data.maxKnownMessageId {
                                    data.maxKnownMessageId = id.id
                                    data.incomingUnreadCount += 1

                                    if let entry = StoredMessageHistoryThreadInfo(data) {
                                        transaction.setMessageHistoryThreadInfo(peerId: id.peerId, threadId: threadId, info: entry)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }

        // A difference folds the edit of a message created in its range into `new_messages` (the message with its edit
        // date, no `updateEditMessage`), so the in-order store of an edited message is an edit too: a fetch in flight
        // stores it in its older answer's place (`recordMessageEdit`, as `applyEditMessage`). Only in-order delivery: a
        // dialog's top (`.UpperHistoryBlock`) or a `.Random` copy may be older than an edit recorded meanwhile.
        if location == .InOrder {
            for message in messages where message.attributes.contains(where: { $0 is EditedMessageAttribute }) {
                if case let .Id(id) = message.id, let previous = transaction.getMessage(id),
                   let edit = message.attributes.first(where: { $0 is EditedMessageAttribute }) as? EditedMessageAttribute {
                    vgAddEditLogEntry(transaction: transaction, previous: previous, newText: message.text, date: edit.date)
                }
                transaction.recordMessageEdit(message)
            }
        }

        var messages = messages

        if atTheTop {
            // A stored draft's row goes to the first message by its author that replaces it, once per replay
            // (`liveTypingDraftStableIdsTakenByMessages`). Anyone else's message (the account's own, sent from another
            // device) cancels the draft without turning the partial reply into it.
            let takeDraftRow: (Int, UInt32, PeerId) -> Void = { index, stableId, authorId in
                guard authorId == messages[index].authorId, self.liveTypingDraftStableIdsTakenByMessages.insert(stableId).inserted else {
                    return
                }
                messages[index] = messages[index].withUpdatedCustomStableId(stableId)
            }
            for i in 0 ..< messages.count {
                let message = messages[i]
                let chatPeerId = message.id.peerId
                let key = PeerAndThreadId(peerId: chatPeerId, threadId: message.threadId)
                let allKey = PeerAndThreadId(peerId: chatPeerId, threadId: nil)

                // The draft ends with its author's message: an update the server delivers after it, dated no later,
                // must not start the draft again. Recorded for the draft's own ids only, under both keys a thread
                // draft is stored at, so another topic's peer-wide copy is not ended by it.
                let endDraft: (Int64, PeerId) -> Void = { id, authorId in
                    guard authorId == message.authorId else {
                        return
                    }
                    self.liveTypingDraftIdsEndedByMessages[key, default: [:]][id] = message.timestamp + liveTypingDraftMessageEndSlack
                    self.liveTypingDraftIdsEndedByMessages[allKey, default: [:]][id] = message.timestamp + liveTypingDraftMessageEndSlack
                }
                // A stop ends its draft whoever the message is from; the `.cancel` below replaces it in both lists, the
                // peer-wide one holding every topic's stops.
                for (stopKey, updates) in [(key, liveTypingDraftUpdates[key]), (allKey, liveTypingDraftUpdates[allKey])] {
                    for update in updates ?? [] {
                        if case let .stop(randomId, timestamp) = update {
                            self.liveTypingDraftIdsEndedByMessages[stopKey, default: [:]][randomId] = timestamp + liveTypingDraftStopSlack
                        }
                    }
                }
                if let discarded = liveTypingDraftUpdates[key] {
                    for update in discarded {
                        if case let .update(value) = update {
                            endDraft(value.id, value.authorId)
                        }
                    }
                    if let currentDraft = transaction.getCurrentTypingDraft(location: key) {
                        endDraft(currentDraft.id, currentDraft.authorId)
                        // The draft's last update came in this batch too: the message still takes over the row on
                        // screen, or the reply would be drawn anew and its reveal start again.
                        takeDraftRow(i, currentDraft.stableId, currentDraft.authorId)
                    }
                    liveTypingDraftUpdates[key] = [.cancel(updatedTimestamp: message.timestamp)]
                    liveTypingDraftUpdates[allKey] = [.cancel(updatedTimestamp: message.timestamp)]
                } else if let currentDraft = transaction.getCurrentTypingDraft(location: key) {
                    endDraft(currentDraft.id, currentDraft.authorId)
                    liveTypingDraftUpdates[key] = [.cancel(updatedTimestamp: message.timestamp)]
                    liveTypingDraftUpdates[allKey] = [.cancel(updatedTimestamp: message.timestamp)]
                    takeDraftRow(i, currentDraft.stableId, currentDraft.authorId)
                }
            }
        }

        let _ = transaction.addMessages(messages, location: location)
        if atTheTop {
            for message in messages {
                let chatPeerId = message.id.peerId
                if let authorId = message.authorId {
                    let activityValue: PeerInputActivity? = nil
                    if updatedTypingActivities[PeerActivitySpace(peerId: chatPeerId, category: .global)] == nil {
                        updatedTypingActivities[PeerActivitySpace(peerId: chatPeerId, category: .global)] = [authorId: activityValue]
                    } else {
                        updatedTypingActivities[PeerActivitySpace(peerId: chatPeerId, category: .global)]![authorId] = activityValue
                    }
                    if let threadId = message.threadId {
                        if updatedTypingActivities[PeerActivitySpace(peerId: chatPeerId, category: .thread(threadId))] == nil {
                            updatedTypingActivities[PeerActivitySpace(peerId: chatPeerId, category: .thread(threadId))] = [authorId: activityValue]
                        } else {
                            updatedTypingActivities[PeerActivitySpace(peerId: chatPeerId, category: .thread(threadId))]![authorId] = activityValue
                        }

                    }
                }

                if case let .Id(id) = message.id {
                    let peerIdAndMessageNamespace = PeerIdAndMessageNamespace(peerId: id.peerId, namespace: id.namespace)

                    if let currentId = topUpperHistoryBlockMessages[peerIdAndMessageNamespace] {
                        if currentId < id.id {
                            topUpperHistoryBlockMessages[peerIdAndMessageNamespace] = id.id
                        }
                    } else {
                        topUpperHistoryBlockMessages[peerIdAndMessageNamespace] = id.id
                    }

                    for media in message.media {
                        if let action = media as? TelegramMediaAction {
                            if message.id.peerId.namespace == Namespaces.Peer.CloudGroup, case let .groupMigratedToChannel(channelId) = action.action {
                                transaction.updatePeerCachedData(peerIds: [channelId], update: { peerId, current in
                                    var current = current as? CachedChannelData ?? CachedChannelData()
                                    if current.associatedHistoryMessageId == nil {
                                        current = current.withUpdatedMigrationReference(ChannelMigrationReference(maxMessageId: id))
                                    }
                                    return current
                                })
                            }
                            switch action.action {
                            case let .setChatTheme(chatTheme):
                                transaction.updatePeerCachedData(peerIds: [message.id.peerId], update: { peerId, current in
                                    var current = current
                                    if current == nil {
                                        if peerId.namespace == Namespaces.Peer.CloudUser {
                                            current = CachedUserData()
                                        } else if peerId.namespace == Namespaces.Peer.CloudGroup {
                                            current = CachedGroupData()
                                        } else if peerId.namespace == Namespaces.Peer.CloudChannel {
                                            current = CachedChannelData()
                                        }
                                    }
                                    if let cachedData = current as? CachedUserData {
                                        return cachedData.withUpdatedChatTheme(!chatTheme.isEmpty ? chatTheme : nil)
                                    } else if let cachedData = current as? CachedGroupData {
                                        return cachedData.withUpdatedChatTheme(!chatTheme.isEmpty ? chatTheme : nil)
                                    } else if let cachedData = current as? CachedChannelData {
                                        return cachedData.withUpdatedChatTheme(!chatTheme.isEmpty ? chatTheme : nil)
                                    } else {
                                        return current
                                    }
                                })
                            case .groupCreated, .channelMigratedFromGroup:
                                let holesAtHistoryStart = transaction.getHole(containing: MessageId(peerId: chatPeerId, namespace: Namespaces.Message.Cloud, id: id.id - 1))
                                for (space, _) in holesAtHistoryStart {
                                    transaction.removeHole(peerId: chatPeerId, threadId: nil, namespace: Namespaces.Message.Cloud, space: MessageHistoryHoleOperationSpace(space), range: 1 ... id.id)
                                }
                            case let .setChatWallpaper(wallpaper, _):
                                if message.authorId == accountPeerId {
                                    transaction.updatePeerCachedData(peerIds: [message.id.peerId], update: { peerId, current in
                                        var current = current
                                        if current == nil {
                                            if peerId.namespace == Namespaces.Peer.CloudUser {
                                                current = CachedUserData()
                                            }
                                        }
                                        if let cachedData = current as? CachedUserData {
                                            return cachedData.withUpdatedWallpaper(wallpaper)
                                        } else {
                                            return current
                                        }
                                    })
                                }
                            case let .copyProtectionToggle(_, newValue):
                                transaction.updatePeerCachedData(peerIds: [message.id.peerId], update: { peerId, current in
                                    if let previous = current as? CachedUserData {
                                        var updatedFlags = previous.flags
                                        if newValue {
                                            updatedFlags.insert(.copyProtectionEnabled)
                                        } else {
                                            updatedFlags.remove(.copyProtectionEnabled)
                                        }
                                        return previous.withUpdatedFlags(updatedFlags)
                                    }
                                    return current
                                })
                            default:
                                break
                            }
                        }
                    }

                    if message.flags.contains(.Incoming), let authorId = message.authorId {
                        for attribute in message.attributes {
                            if let attribute = attribute as? GuestChatMessageAttribute, attribute.peerId == accountPeerId {
                                recentlyUsedGuestChatBots.insert(authorId)
                                break
                            }
                        }
                    }
                }
                if !message.flags.contains(.Incoming) && !message.flags.contains(.Unsent) {
                    if message.id.peerId.namespace == Namespaces.Peer.CloudChannel {
                        slowModeLastMessageTimeouts[message.id.peerId] = max(slowModeLastMessageTimeouts[message.id.peerId] ?? 0, message.timestamp)
                    }
                }

                if !message.flags.contains(.Incoming), message.forwardInfo == nil {
                    if [Namespaces.Peer.CloudGroup, Namespaces.Peer.CloudChannel].contains(message.id.peerId.namespace), let peer = transaction.getPeer(message.id.peerId), peer.isCopyProtectionEnabled {

                    } else if message.id.peerId.namespace == Namespaces.Peer.CloudUser, let cachedUserData = transaction.getPeerCachedData(peerId: message.id.peerId) as? CachedUserData, cachedUserData.flags.contains(.copyProtectionEnabled) || cachedUserData.flags.contains(.myCopyProtectionEnabled) {

                    } else {
                        inner: for media in message.media {
                            if let file = media as? TelegramMediaFile {
                                for attribute in file.attributes {
                                    switch attribute {
                                        case let .Sticker(_, packReference, _):
                                            if let index = message.index, packReference != nil {
                                                if let (currentIndex, _) = recentlyUsedStickers[file.fileId] {
                                                    if currentIndex < index {
                                                        recentlyUsedStickers[file.fileId] = (index, file)
                                                    }
                                                } else {
                                                    recentlyUsedStickers[file.fileId] = (index, file)
                                                }
                                            }
                                        case .Animated:
                                            if let index = message.index {
                                                if let (currentIndex, _) = recentlyUsedGifs[file.fileId] {
                                                    if currentIndex < index {
                                                        recentlyUsedGifs[file.fileId] = (index, file)
                                                    }
                                                } else {
                                                    recentlyUsedGifs[file.fileId] = (index, file)
                                                }
                                            }
                                        default:
                                            break
                                    }
                                }
                                break inner
                            }
                        }
                    }
                }
            }
        }
    }
    
    func applyAddScheduledMessages(_ messages: [StoreMessage]) {
        for message in messages {
            if case let .Id(id) = message.id, let _ = transaction.getMessage(id) {
                transaction.updateMessage(id) { _ -> PostboxUpdateMessage in
                    return .update(message)
                }
            } else {
                let _ = transaction.addMessages(messages, location: .Random)
            }
        }
    }
    
    func applyAddQuickReplyMessages(_ messages: [StoreMessage]) {
        for message in messages {
            if case let .Id(id) = message.id, let _ = transaction.getMessage(id) {
                transaction.updateMessage(id) { _ -> PostboxUpdateMessage in
                    return .update(message)
                }
            } else {
                let _ = transaction.addMessages(messages, location: .Random)
            }
        }
    }
    
    func applyUpsertEphemeralReplacement(_ anchorMessageId: MessageId, _ message: StoreMessage) {
        upsertEphemeralReplacement(transaction: transaction, anchorMessageId: anchorMessageId, message: message)
    }
    
    func applyDeleteEphemeralMessages(_ peerId: PeerId, _ ids: [Int32]) {
        deleteEphemeralMessages(transaction: transaction, peerId: peerId, ids: ids)
    }
    
    func applyDeleteMessagesWithGlobalIds(_ ids: [Int32]) {
        // MARK: VadoGram — anti-revoke: keep server-deleted cloud messages, flagged for the deleted marker
        if SGSimpleSettings.shared.keepDeletedMessages {
            // MARK: VGram — chat types the user turned off are deleted as usual
            let all = transaction.messageIdsForGlobalIds(ids)
            let kept = all.filter { vgKeepsDeletedMessages(transaction: transaction, peerId: $0.peerId) }
            sgMarkMessagesAsDeleted(transaction: transaction, ids: kept)
            if kept.count == all.count {
                return
            }
            let keptSet = Set(kept)
            let rest = all.filter { !keptSet.contains($0) }
            _internal_deleteMessages(transaction: transaction, mediaBox: mediaBox, ids: rest, manualAddMessageThreadStatsDifference: { id, add, remove in
                self.addMessageThreadStatsDifference(threadKey: id, remove: remove, addedMessagePeer: nil, addedMessageId: nil, isOutgoing: false)
            })
            deletedMessageIds.append(contentsOf: rest.map { .messageId($0) })
            return
        }
        // An id that names no stored message names no chat: the counters that could count it are forgotten.
        let attributed = transaction.messageIdsForGlobalIds(ids).count
        var resourceIds: [MediaResourceId] = []
        transaction.deleteMessagesWithGlobalIds(ids, forEachMedia: { media in
            addMessageMediaResourceIdsToRemove(media: media, resourceIds: &resourceIds)
        })
        if !resourceIds.isEmpty {
            let _ = mediaBox.removeCachedResources(Array(Set(resourceIds)), force: true).start()
        }
        deletedMessageIds.append(contentsOf: ids.map { .global($0) })
        if attributed < Set(ids).count {
            forgetMessageCountersOfUnattributedIds(transaction: transaction)
        }
    }
    
    func applyDeleteMessages(_ ids: [MessageId]) {
        // MARK: VadoGram — anti-revoke for private chats, groups and channels. Only cloud messages are
        // kept: scheduled messages and quick replies are removed by the server for normal reasons.
        if SGSimpleSettings.shared.keepDeletedMessages {
            let kept = ids.filter { $0.namespace == Namespaces.Message.Cloud && vgKeepsDeletedMessages(transaction: transaction, peerId: $0.peerId) }
            sgMarkMessagesAsDeleted(transaction: transaction, ids: kept)
            let keptSet = Set(kept)
            let rest = ids.filter { !keptSet.contains($0) }
            if rest.isEmpty {
                return
            }
            _internal_deleteMessages(transaction: transaction, mediaBox: mediaBox, ids: rest, manualAddMessageThreadStatsDifference: { id, add, remove in
                self.addMessageThreadStatsDifference(threadKey: id, remove: remove, addedMessagePeer: nil, addedMessageId: nil, isOutgoing: false)
            })
            deletedMessageIds.append(contentsOf: rest.map { .messageId($0) })
            return
        }
        _internal_deleteMessages(transaction: transaction, mediaBox: mediaBox, ids: ids, manualAddMessageThreadStatsDifference: { id, add, remove in
            self.addMessageThreadStatsDifference(threadKey: id, remove: remove, addedMessagePeer: nil, addedMessageId: nil, isOutgoing: false)
        })
        deletedMessageIds.append(contentsOf: ids.map { .messageId($0) })
    }
    
    func applyUpdateMinAvailableMessage(_ id: MessageId) {
        if let message = transaction.getMessage(id) {
            updatePeerChatInclusionWithMinTimestamp(transaction: transaction, id: id.peerId, minTimestamp: message.timestamp, forceRootGroupIfNotExists: false)
        }
        if vgKeepDeletedRange(transaction: transaction, through: id) { return }
        var resourceIds: [MediaResourceId] = []
        transaction.deleteMessagesInRange(peerId: id.peerId, namespace: id.namespace, minId: 1, maxId: id.id, forEachMedia: { media in
            addMessageMediaResourceIdsToRemove(media: media, resourceIds: &resourceIds)
        })
        if !resourceIds.isEmpty {
            let _ = mediaBox.removeCachedResources(Array(Set(resourceIds)), force: true).start()
        }
    }
    
    func applyEditMessage(_ id: MessageId, _ message: StoreMessage) {
        var generatedEvent: (reactionAuthor: Peer, reaction: MessageReaction.Reaction, message: Message, timestamp: Int32)?
        transaction.updateMessage(id, update: { previousMessage in
            let peers: [PeerId:Peer] = previousMessage.peers.reduce([:], { current, value in
                var current = current
                current[value.0] = value.1
                return current
            })

            if let message = locallyRenderedMessage(message: message, peers: peers) {
                generatedEvent = reactionGeneratedEvent(previousMessage.reactionsAttribute, message.reactionsAttribute, message: message, transaction: transaction)
            }

            return .update(mergedServerMessageUpdate(previous: previousMessage, updated: message, transaction: transaction))
        })
        // A fetch in flight may be bringing the message with its old content, over the edited one or, with none stored
        // here, instead of it; it stores this edit in its place (Postbox's record of recent edits,
        // `fetchedMessagesWithRecentEdits`; owner decision 2026-10-25).
        transaction.recordMessageEdit(message)
        if let generatedEvent = generatedEvent {
            addedReactionEvents.append(generatedEvent)
        }
    }
    
    func applyUpdateMessagePoll(_ pollId: MediaId, _ apiPoll: Api.Poll?, _ results: Api.PollResults, _ messageId: MessageId?, _ threadId: Int64?) {
        // The message the update names, if it is not stored: its vote membership by id (min results say nothing). A
        // stored message's poll moves through the media update below.
        if let messageId, !transaction.messageExists(id: messageId), let hasUnseenVotes = TelegramMediaPollResults(apiResults: results).hasUnseenVotes {
            updateUnstoredMessageCounters(transaction: transaction, id: messageId, threadId: threadId, kinds: [.pollVote], isMember: hasUnseenVotes)
        }
        if let poll = transaction.getMedia(pollId) as? TelegramMediaPoll {
            var updatedPoll = poll
            let resultsMin: Bool
            switch results {
            case let .pollResults(pollResultsData):
                let flags = pollResultsData.flags
                resultsMin = (flags & (1 << 0)) != 0
            }
            if let apiPoll = apiPoll {
                switch apiPoll {
                case let .poll(pollData):
                    let (id, flags, question, answers, closePeriod, closeDate, pollHash, countries) = (pollData.id, pollData.flags, pollData.question, pollData.answers, pollData.closePeriod, pollData.closeDate, pollData.hash, pollData.countriesIso2)
                    let publicity: TelegramMediaPollPublicity
                    if (flags & (1 << 1)) != 0 {
                        publicity = .public
                    } else {
                        publicity = .anonymous
                    }
                    let kind: TelegramMediaPollKind
                    if (flags & (1 << 3)) != 0 {
                        kind = .quiz(multipleAnswers: (flags & (1 << 2)) != 0)
                    } else {
                        kind = .poll(multipleAnswers: (flags & (1 << 2)) != 0)
                    }
                    let openAnswers = (flags & (1 << 6)) != 0
                    let revotingDisabled = (flags & (1 << 7)) != 0
                    let shuffleAnswers = (flags & (1 << 8)) != 0
                    let hideResultsUntilClose = (flags & (1 << 9)) != 0
                    let isCreator = (flags & (1 << 10)) != 0
                    let restrictToSubscribers = (flags & (1 << 11)) != 0

                    let questionText: String
                    let questionEntities: [MessageTextEntity]
                    switch question {
                    case let .textWithEntities(textWithEntitiesData):
                        let (text, entities) = (textWithEntitiesData.text, textWithEntitiesData.entities)
                        questionText = text
                        questionEntities = messageTextEntitiesFromApiEntities(entities)
                    }

                    updatedPoll = TelegramMediaPoll(pollId: MediaId(namespace: Namespaces.Media.CloudPoll, id: id), publicity: publicity, kind: kind, text: questionText, textEntities: questionEntities, options: answers.map(TelegramMediaPollOption.init(apiOption:)), correctAnswers: nil, results: poll.results, isClosed: (flags & (1 << 0)) != 0, deadlineTimeout: closePeriod, deadlineDate: closeDate, pollHash: pollHash, openAnswers: openAnswers, revotingDisabled: revotingDisabled, shuffleAnswers: shuffleAnswers, hideResultsUntilClose: hideResultsUntilClose, isCreator: isCreator, attachedMedia: poll.attachedMedia, restrictToSubscribers: restrictToSubscribers, countries: countries ?? [])
                }
            }
            updatedPoll = updatedPoll.withUpdatedResults(TelegramMediaPollResults(apiResults: results), min: resultsMin)
            // A read of the message's votes here the server has not acknowledged: the update may predate it, so it is
            // kept seen (`messageCounterKeptOut`). An update naming no message is applied as it is.
            var keptOutMessage: Message?
            if let messageId, updatedPoll.results.hasUnseenVotes == true, transaction.getPendingMessageAction(type: .readReactionOrPollVote, id: messageId) != nil {
                updatedPoll = updatedPoll.withoutUnreadResults()
                keptOutMessage = transaction.getMessage(messageId)
            }
            updateMessageMedia(transaction: transaction, id: pollId, media: updatedPoll)
            if let keptOutMessage {
                messageCounterKeptOut(transaction: transaction, id: keptOutMessage.id, threadId: keptOutMessage.threadId, kind: .pollVote)
            }
        }
    }
    
    func applyUpdateMedia(_ id: MediaId, _ media: Media?) {
        recordUpdatedWebpage(id, media: media, into: &updatedWebpages)
        updateMessageMedia(transaction: transaction, id: id, media: media)
    }
    
    func applyUpdateMessagesPinned(_ messageIds: [MessageId], _ pinned: Bool) {
        for id in messageIds {
            transaction.updateMessage(id, update: { currentMessage in
                var tags = currentMessage.tags
                let attributes = currentMessage.attributes
                if pinned {
                    tags.insert(.pinned)
                } else {
                    tags.remove(.pinned)
                }

                if tags == currentMessage.tags {
                    return .skip
                }

                return .update(StoreMessage(updating: currentMessage, attributes: attributes, tags: tags))
            })
        }
    }
    
    func applyUpdateMessageImpressionCount(_ id: MessageId, _ count: Int32) {
        transaction.updateMessage(id, update: { currentMessage in
            var attributes = currentMessage.attributes
            loop: for j in 0 ..< attributes.count {
                if let attribute = attributes[j] as? ViewCountMessageAttribute {
                    attributes[j] = ViewCountMessageAttribute(count: max(attribute.count, Int(count)))
                    break loop
                }
            }
            return .update(StoreMessage(updating: currentMessage, attributes: attributes, tags: currentMessage.tags))
        })
    }
    
    /// A server draft (M6b task 8, owner: "Newer wins"): applied only when its date is at or after the local draft's
    /// timestamp, as `_internal_applyFetchedChatInputStates` guards a fetched one; an older one is skipped (logged) and the
    /// local draft goes on syncing. A draft without a date, or a chat without a local draft, is applied as before.
    func applyUpdateChatInputState(_ peerId: PeerId, _ threadId: Int64?, _ inputState: SynchronizeableChatInputState?, date: Int32?) {
        if let date {
            let stored: StoredPeerChatInterfaceState?
            if let threadId {
                stored = transaction.getPeerChatThreadInterfaceState(peerId, threadId: threadId)
            } else {
                stored = transaction.getPeerChatInterfaceState(peerId)
            }
            // A local clear keeps its time too (`localDraftTimestamp`; the truth server's drafts, finding C'; owner,
            // 2026-11-05: "Timestamp clears (Recommended)"): an older server draft does not undo it.
            if let data = stored?.data, let localTimestamp = (try? AdaptedPostboxDecoder().decode(InternalChatInterfaceState.self, from: data))?.localDraftTimestamp, date < localTimestamp {
                Logger.shared.log("State", "draft of \(peerId) thread \(String(describing: threadId)) dated \(date) is older than the local draft's \(localTimestamp): skipped")
                return
            }
        }
        // A server clear keeps its date, as a local one does.
        _internal_updateChatInputState(transaction: transaction, peerId: peerId, threadId: threadId, inputState: inputState, clearedAt: inputState == nil ? date : nil)
    }
    
    func applyUpdateMessageReactions(_ messageId: MessageId, _ threadId: Int64?, _ reactions: Api.MessageReactions) {
        if !transaction.messageExists(id: messageId) {
            // A message that is not stored: its reaction membership by id (min reactions carry no unread ones).
            if case let .messageReactions(messageReactionsData) = reactions, (messageReactionsData.flags & (1 << 0)) == 0 {
                updateUnstoredMessageCounters(transaction: transaction, id: messageId, threadId: threadId, kinds: [.reaction], isMember: ReactionsMessageAttribute(apiReactions: reactions).hasUnseen)
            }
            return
        }
        // A read of the message's reactions here the server has not acknowledged: the update may predate it, so it is
        // kept seen (`messageCounterKeptOut`).
        let readPending = transaction.getPendingMessageAction(type: .readReactionOrPollVote, id: messageId) != nil
        var keptOutThreadId: Int64??
        transaction.updateMessage(messageId, update: { currentMessage in
            var updatedReactions = ReactionsMessageAttribute(apiReactions: reactions)

            var attributes = currentMessage.attributes
            var added = false
            loop: for j in 0 ..< attributes.count {
                if let attribute = attributes[j] as? ReactionsMessageAttribute {
                    added = true
                    updatedReactions = attribute.withUpdatedResults(reactions)
                    if readPending && updatedReactions.hasUnseen {
                        updatedReactions = updatedReactions.withAllSeen()
                        keptOutThreadId = .some(currentMessage.threadId)
                    }

                    if updatedReactions == attribute {
                        return .skip
                    }
                    attributes[j] = updatedReactions
                    break loop
                }
            }
            if !added {
                if readPending && updatedReactions.hasUnseen {
                    updatedReactions = updatedReactions.withAllSeen()
                    keptOutThreadId = .some(currentMessage.threadId)
                }
                attributes.append(updatedReactions)
            }

            let tags = currentMessage.tags

            return .update(StoreMessage(updating: currentMessage, attributes: attributes, tags: tags))
        })
        if let keptOutThreadId {
            messageCounterKeptOut(transaction: transaction, id: messageId, threadId: keptOutThreadId, kind: .reaction)
        }
    }
    
    func applyUpdateAudioTranscription(_ messageId: MessageId, _ id: Int64, _ isPending: Bool, _ text: String) {
        transaction.updateMessage(messageId, update: { currentMessage in
            var attributes = currentMessage.attributes
            var found = false
            loop: for j in 0 ..< attributes.count {
                if let attribute = attributes[j] as? AudioTranscriptionMessageAttribute {
                    attributes[j] = AudioTranscriptionMessageAttribute(id: id, text: text, isPending: isPending, didRate: attribute.didRate, error: nil)
                    found = true
                    break loop
                }
            }
            if !found {
                attributes.append(AudioTranscriptionMessageAttribute(id: id, text: text, isPending: isPending, didRate: false, error: nil))
            }

            return .update(StoreMessage(updating: currentMessage, attributes: attributes, tags: currentMessage.tags))
        })
    }
    
    func applyUpdateExtendedMedia(_ messageId: MessageId, _ apiExtendedMedia: [Api.MessageExtendedMedia]) {
        transaction.updateMessage(messageId, update: { currentMessage in
            var media = currentMessage.media
            let invoice = media.first(where: { $0 is TelegramMediaInvoice }) as? TelegramMediaInvoice
            let paidContent = media.first(where: { $0 is TelegramMediaPaidContent }) as? TelegramMediaPaidContent

            var storeForwardInfo: StoreMessageForwardInfo?
            if let forwardInfo = currentMessage.forwardInfo {
                storeForwardInfo = StoreMessageForwardInfo(authorId: forwardInfo.author?.id, sourceId: forwardInfo.source?.id, sourceMessageId: forwardInfo.sourceMessageId, date: forwardInfo.date, authorSignature: forwardInfo.authorSignature, psaType: forwardInfo.psaType, flags: forwardInfo.flags)
            }

            let updatedExtendedMedia = apiExtendedMedia.compactMap { TelegramExtendedMedia(apiExtendedMedia: $0, peerId: messageId.peerId) }

            if let first = updatedExtendedMedia.first, case .full = first {
                if var invoice = invoice {
                    media = media.filter { !($0 is TelegramMediaInvoice) }
                    invoice = invoice.withUpdatedExtendedMedia(first)
                    media.append(invoice)
                }
                if var paidContent = paidContent {
                    media = media.filter { !($0 is TelegramMediaPaidContent) }
                    paidContent = paidContent.withUpdatedExtendedMedia(updatedExtendedMedia)
                    media.append(paidContent)
                }
            }

            // A full rebuild: the media changes, and StoreMessage(updating:attributes:tags:) keeps the stored media.
            return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: currentMessage.attributes, media: media))
        })
    }
    
    /// widget-sandbox v0.2: the bot's edit of a stored message widget's state, nothing else of the message changed. The
    /// edit is recorded (`recordMessageEdit`), so a fill already in flight stores it in its older answer's place, as an
    /// `updateEditMessage` is. A message not stored, without a widget, or left as it was changes nothing.
    func applyUpdateMessageWidgetData(_ messageId: MessageId, chatData: MessageWidgetDataChange, publicData: MessageWidgetDataChange, publicDataHash: Int64?) {
        var edited: StoreMessage?
        transaction.updateMessage(messageId, update: { currentMessage in
            guard let widget = currentMessage.media.first(where: { $0 is TelegramMediaWidget }) as? TelegramMediaWidget else {
                return .skip
            }
            let updated = widget.withUpdatedState(chatData: chatData, publicData: publicData, publicDataHash: publicDataHash)
            if updated.isEqual(to: widget) {
                return .skip
            }
            let message = storeMessageReplacingWidget(currentMessage, widget: updated)
            edited = message
            return .update(message)
        })
        if let edited {
            transaction.recordMessageEdit(edited)
        }
    }

    func applyReportMessageDelivery(_ messageIds: [MessageId]) {
        reportMessageDelivery = Set(messageIds)
    }
}

// MARK: VadoGram — anti-revoke: flag a kept message with SGDeletedMessageAttribute and log it.
// Runs inside the replay transaction; idempotent when a replay re-delivers the same deletion.
// MARK: VGram — which kinds of chats keep deleted messages (Ninja → "Сохранять удалённое"): private chats,
// groups, channels and bots each have their own switch, all on by default.
func vgKeepsDeletedMessages(transaction: Transaction, peerId: PeerId) -> Bool {
    let defaults = UserDefaults.standard
    func isOn(_ key: String) -> Bool {
        return (defaults.object(forKey: key) as? Bool) ?? true
    }
    guard let peer = transaction.getPeer(peerId) else {
        return true
    }
    if let user = peer as? TelegramUser {
        return user.botInfo != nil ? isOn("vadogram.keepDeletedBots") : isOn("vadogram.keepDeletedPrivate")
    }
    if peer is TelegramSecretChat {
        return isOn("vadogram.keepDeletedPrivate")
    }
    if let channel = peer as? TelegramChannel, case .broadcast = channel.info {
        return isOn("vadogram.keepDeletedChannels")
    }
    return isOn("vadogram.keepDeletedGroups")
}

// Both channelAvailableMessages and a full channel refresh can invalidate a
// prefix without sending any individual delete updates. Keep the actual rows
// and their media in this case too. Do not modify the table while enumerating.
func vgKeepDeletedRange(transaction: Transaction, through upper: MessageId) -> Bool {
    guard upper.namespace == Namespaces.Message.Cloud, upper.id > 0,
          SGSimpleSettings.shared.keepDeletedMessages,
          vgKeepsDeletedMessages(transaction: transaction, peerId: upper.peerId) else { return false }
    var ids: [MessageId] = []
    transaction.withAllMessages(peerId: upper.peerId, namespace: upper.namespace) { message in
        if message.id.id > 0 && message.id.id <= upper.id && !message.attributes.contains(where: { $0 is SGDeletedMessageAttribute }) {
            ids.append(message.id)
        }
        return true
    }
    sgMarkMessagesAsDeleted(transaction: transaction, ids: ids)
    return true
}

func sgMarkMessagesAsDeleted(transaction: Transaction, ids: [MessageId]) {
    if ids.isEmpty {
        return
    }
    let timestamp = Int32(CFAbsoluteTimeGetCurrent() + NSTimeIntervalSince1970)
    var deletedIncoming: [MessageIndex] = []
    let batched = ids.count >= 16
    if batched {
        vgLogDeletedBatch(transaction: transaction, ids: ids, timestamp: timestamp)
    }
    for id in ids {
        guard let message = transaction.getMessage(id) else {
            continue
        }
        if message.attributes.contains(where: { $0 is SGDeletedMessageAttribute }) {
            continue
        }
        if message.flags.contains(.Incoming), !message.media.contains(where: { $0 is TelegramMediaAction }) {
            deletedIncoming.append(message.index)
        }
        if !batched {
            sgAddDeletedMessagesLogEntry(transaction: transaction, message: message, deletedDate: timestamp)
        }
        transaction.updateMessage(id, update: { current in
            var storeForwardInfo: StoreMessageForwardInfo?
            if let forwardInfo = current.forwardInfo {
                storeForwardInfo = StoreMessageForwardInfo(authorId: forwardInfo.author?.id, sourceId: forwardInfo.source?.id, sourceMessageId: forwardInfo.sourceMessageId, date: forwardInfo.date, authorSignature: forwardInfo.authorSignature, psaType: forwardInfo.psaType, flags: forwardInfo.flags)
            }
            return .update(StoreMessage(id: current.id, customStableId: nil, globallyUniqueId: current.globallyUniqueId, groupingKey: current.groupingKey, threadId: current.threadId, timestamp: current.timestamp, flags: StoreMessageFlags(current.flags), tags: current.tags, globalTags: current.globalTags, localTags: current.localTags, forwardInfo: storeForwardInfo, authorId: current.author?.id, text: current.text, attributes: current.attributes.filter { !($0 is AutoremoveTimeoutMessageAttribute) } + [SGDeletedMessageAttribute(timestamp: timestamp)], media: current.media))
        })
    }
    vgRecordDeletions(transaction, indices: deletedIncoming)
}

// MARK: VGram — deletions that arrive as a push while the app is closed. The notification extension used to
// remove the message from the shared database for good, so it was never kept as deleted. With "keep deleted
// messages" on, cloud messages are flagged as deleted instead, like deletions that arrive while the app runs.
public func vgNotificationServiceKeepsDeleted() -> Bool {
    return SGSimpleSettings.shared.keepDeletedMessages
}

/// pushTexts: for each deleted message, the title, text and date of its notification still on the screen (item 95).
public func vgNotificationServiceDeleteMessages(transaction: Transaction, mediaBox: MediaBox, ids: [MessageId], pushTexts: [MessageId: (title: String, text: String, date: Int32)] = [:]) {
    if SGSimpleSettings.shared.keepDeletedMessages {
        let now = Int32(Date().timeIntervalSince1970)
        let kept = ids.filter { $0.namespace == Namespaces.Message.Cloud && vgKeepsDeletedMessages(transaction: transaction, peerId: $0.peerId) }
        for id in kept {
            guard transaction.getMessage(id) == nil, let push = pushTexts[id], !push.text.isEmpty else {
                continue
            }
            vgAddPushDeletedLogEntry(transaction: transaction, id: id, text: push.text, date: push.date, deletedDate: now, chatTitle: push.title)
        }
        sgMarkMessagesAsDeleted(transaction: transaction, ids: kept)
        let keptSet = Set(kept)
        let rest = ids.filter { !keptSet.contains($0) }
        if !rest.isEmpty {
            _internal_deleteMessages(transaction: transaction, mediaBox: mediaBox, ids: rest, deleteMedia: true)
        }
    } else {
        _internal_deleteMessages(transaction: transaction, mediaBox: mediaBox, ids: ids, deleteMedia: true)
    }
}

// MARK: VGram — change a message's text on this device only (idea from AorusGram). Nothing is sent; a later edit
// by its author replaces it again. The first local edit keeps the original text and formatting so it can be restored.
private let vgLocalEditOriginalsKey = "vadogram.localEditOriginals"

private func vgLocalEditKey(_ id: MessageId) -> String {
    return "\(id.peerId.toInt64()):\(id.namespace):\(id.id)"
}

private func vgOriginalKey(_ id: MessageId, accountId: PeerId?, originals: [String: Any]) -> String {
    let legacy = vgLocalEditKey(id)
    guard let accountId else { return legacy }
    let scoped = "\(accountId.toInt64())|\(legacy)"
    // Originals saved before account scoping remain restorable.
    return originals[scoped] == nil && originals[legacy] != nil ? legacy : scoped
}

public func vgHasLocalEditOriginal(id: MessageId, accountId: PeerId? = nil) -> Bool {
    let originals = UserDefaults.standard.dictionary(forKey: vgLocalEditOriginalsKey) ?? [:]
    return originals[vgOriginalKey(id, accountId: accountId, originals: originals)] != nil
}

private func vgStoreUpdate(_ current: Message, text: String, entities: TextEntitiesMessageAttribute?, media: [Media]? = nil, timestamp: Int32? = nil, groupingKey: Int64? = nil, ungroup: Bool = false) -> StoreMessage {
    var storeForwardInfo: StoreMessageForwardInfo?
    if let forwardInfo = current.forwardInfo {
        storeForwardInfo = StoreMessageForwardInfo(authorId: forwardInfo.author?.id, sourceId: forwardInfo.source?.id, sourceMessageId: forwardInfo.sourceMessageId, date: forwardInfo.date, authorSignature: forwardInfo.authorSignature, psaType: forwardInfo.psaType, flags: forwardInfo.flags)
    }
    var attributes = current.attributes.filter { !($0 is TextEntitiesMessageAttribute) }
    if let entities {
        attributes.append(entities)
    }
    return StoreMessage(id: current.id, customStableId: nil, globallyUniqueId: current.globallyUniqueId, groupingKey: ungroup ? nil : (groupingKey ?? current.groupingKey), threadId: current.threadId, timestamp: timestamp ?? current.timestamp, flags: StoreMessageFlags(current.flags), tags: current.tags, globalTags: current.globalTags, localTags: current.localTags, forwardInfo: storeForwardInfo, authorId: current.author?.id, text: text, attributes: attributes, media: media ?? current.media)
}

/// Keeps the original text, formatting and media of a message the first time it is changed on this device.
private func vgRememberOriginal(_ current: Message, accountId: PeerId?, includeMedia: Bool, includeTimestamp: Bool = false, added: [String: Int64] = [:]) {
    var originals = UserDefaults.standard.dictionary(forKey: vgLocalEditOriginalsKey) ?? [:]
    let key = vgOriginalKey(current.id, accountId: accountId, originals: originals)
    var entry = (originals[key] as? [String: Any]) ?? [:]
    if entry["text"] == nil {
        entry["text"] = current.text
        if let entities = current.textEntitiesAttribute {
            let encoder = PostboxEncoder()
            encoder.encodeRootObject(entities)
            entry["entities"] = encoder.makeData()
        }
    }
    if includeMedia && entry["media"] == nil {
        var encoded: [Data] = []
        for media in current.media {
            let encoder = PostboxEncoder()
            encoder.encodeRootObject(media)
            encoded.append(encoder.makeData())
        }
        entry["media"] = encoded
    }
    if includeTimestamp && entry["timestamp"] == nil {
        entry["timestamp"] = current.timestamp
    }
    if !added.isEmpty {
        entry["albumAdditions"] = added
    }
    originals[key] = entry
    UserDefaults.standard.set(originals, forKey: vgLocalEditOriginalsKey)
}

// MARK: VGram — swap a message's photo, video or round video for another one on this device only. Nothing is sent.
public func vgReplaceMediaLocally(postbox: Postbox, accountId: PeerId? = nil, id: MessageId, media: Media) -> Signal<Void, NoError> {
    return postbox.transaction { transaction -> Void in
        transaction.updateMessage(id, update: { current in
            vgRememberOriginal(current, accountId: accountId, includeMedia: true)
            // MARK: VGRAM — item 300: a round can't carry text; with the text left on it showed as a plain video
            if let file = media as? TelegramMediaFile, file.isInstantVideo {
                return .update(vgStoreUpdate(current, text: "", entities: nil, media: [media]))
            }
            return .update(vgStoreUpdate(current, text: current.text, entities: current.textEntitiesAttribute, media: [media]))
        })
    }
}

// MARK: VGram — turn any message (sticker, photo, video, voice, file) into plain text on this device only
public func vgReplaceWithTextLocally(postbox: Postbox, accountId: PeerId? = nil, id: MessageId, text: String) -> Signal<Void, NoError> {
    return postbox.transaction { transaction -> Void in
        transaction.updateMessage(id, update: { current in
            vgRememberOriginal(current, accountId: accountId, includeMedia: true)
            return .update(vgStoreUpdate(current, text: text, entities: nil, media: []))
        })
    }
}

public func vgEditMessageLocally(postbox: Postbox, accountId: PeerId? = nil, id: MessageId, text: String) -> Signal<Void, NoError> {
    return postbox.transaction { transaction -> Void in
        transaction.updateMessage(id, update: { current in
            vgRememberOriginal(current, accountId: accountId, includeMedia: false)
            return .update(vgStoreUpdate(current, text: text, entities: nil))
        })
    }
}

// Local history changes only. Recheck before committing because a picker may stay open during sync.
private func vgLocalEditTargets(_ transaction: Transaction, ids: [MessageId]) -> [Message]? {
    guard let first = ids.first, Set(ids).count == ids.count else { return nil }
    let messages = ids.compactMap { transaction.getMessage($0) }
    guard messages.count == ids.count, let head = messages.first,
          messages.allSatisfy({ $0.id.peerId == first.peerId && $0.groupingKey == head.groupingKey
              && ($0.id.namespace == Namespaces.Message.Cloud || $0.id.namespace == Namespaces.Message.Local)
              && $0.flags.intersection([.Unsent, .Sending]).isEmpty }),
          ids.count == 1 || head.groupingKey != nil else { return nil }
    return messages
}

func vgChangeLocalDate(postbox: Postbox, accountId: PeerId, ids: [MessageId], timestamp: Int32) -> Signal<Bool, NoError> {
    return postbox.transaction { transaction -> Bool in
        guard let messages = vgLocalEditTargets(transaction, ids: ids) else { return false }
        for message in messages where message.timestamp != timestamp {
            transaction.updateMessage(message.id, update: { current in
                vgRememberOriginal(current, accountId: accountId, includeMedia: false, includeTimestamp: true)
                return .update(vgStoreUpdate(current, text: current.text, entities: current.textEntitiesAttribute, timestamp: timestamp))
            })
        }
        return true
    }
}

// One item per message keeps Telegram's gallery, thumbnails and album layout in selection order.
// Only a standalone message can grow new local siblings. Existing albums retain their untouched slots.
func vgReplaceLocalAlbum(postbox: Postbox, accountId: PeerId, ids: [MessageId], media: [Media]) -> Signal<Bool, NoError> {
    return postbox.transaction { transaction -> Bool in
        guard !media.isEmpty, media.count <= 10,
              let messages = vgLocalEditTargets(transaction, ids: ids), let first = messages.first else { return false }
        var newGroup: Int64?
        var added: [String: Int64] = [:]
        if media.count > messages.count {
            guard messages.count == 1, first.groupingKey == nil else { return false }
            let group = Int64.random(in: 1 ... Int64.max)
            newGroup = group
            var siblings: [StoreMessage] = []
            for item in media.dropFirst() {
                let uniqueId = Int64.random(in: 1 ... Int64.max)
                siblings.append(StoreMessage(peerId: first.id.peerId, namespace: Namespaces.Message.Local, customStableId: nil,
                    globallyUniqueId: uniqueId, groupingKey: group, threadId: first.threadId, timestamp: first.timestamp,
                    flags: first.flags.contains(.Incoming) ? [.Incoming] : [], tags: [], globalTags: [], localTags: [],
                    forwardInfo: nil, authorId: first.author?.id, text: "", attributes: [], media: [item]))
            }
            for (uniqueId, id) in transaction.addMessages(siblings, location: .Random) {
                added[String(id.id)] = uniqueId
            }
        }
        for (message, item) in zip(messages, media) {
            transaction.updateMessage(message.id, update: { current in
                vgRememberOriginal(current, accountId: accountId, includeMedia: true, added: added)
                return .update(vgStoreUpdate(current, text: current.text, entities: current.textEntitiesAttribute, media: [item], groupingKey: newGroup))
            })
        }
        return true
    }
}

public func vgRestoreLocallyEditedMessage(postbox: Postbox, id: MessageId) -> Signal<Void, NoError> {
    return vgRestoreLocalEdits(postbox: postbox, accountId: nil, ids: [id])
}

func vgRestoreLocalEdits(postbox: Postbox, accountId: PeerId?, ids: [MessageId]) -> Signal<Void, NoError> {
    return postbox.transaction { transaction -> Void in
        var originals = UserDefaults.standard.dictionary(forKey: vgLocalEditOriginalsKey) ?? [:]
        var remove = Set<MessageId>()
        for id in ids {
            let key = vgOriginalKey(id, accountId: accountId, originals: originals)
            guard let entry = originals[key] as? [String: Any], let text = entry["text"] as? String,
                  let message = transaction.getMessage(id) else { continue }
            var entities: TextEntitiesMessageAttribute?
            if let data = entry["entities"] as? Data {
                entities = PostboxDecoder(buffer: MemoryBuffer(data: data)).decodeRootObject() as? TextEntitiesMessageAttribute
            }
            var originalMedia: [Media]?
            if let encoded = entry["media"] as? [Data] {
                let decoded = encoded.compactMap { PostboxDecoder(buffer: MemoryBuffer(data: $0)).decodeRootObject() as? Media }
                guard decoded.count == encoded.count else { continue }
                originalMedia = decoded
            }
            let added = entry["albumAdditions"] as? [String: Int64] ?? [:]
            for (rawId, uniqueId) in added {
                guard let value = Int32(rawId) else { continue }
                let sibling = MessageId(peerId: id.peerId, namespace: Namespaces.Message.Local, id: value)
                if let item = transaction.getMessage(sibling), item.globallyUniqueId == uniqueId,
                   item.groupingKey != nil, item.groupingKey == message.groupingKey {
                    remove.insert(sibling)
                }
            }
            let timestamp = (entry["timestamp"] as? NSNumber)?.int32Value
            transaction.updateMessage(id, update: { current in
                return .update(vgStoreUpdate(current, text: text, entities: entities, media: originalMedia, timestamp: timestamp, ungroup: !added.isEmpty))
            })
            originals.removeValue(forKey: key)
        }
        if !remove.isEmpty {
            transaction.deleteMessages(Array(remove), forEachMedia: nil)
            for id in remove {
                originals.removeValue(forKey: vgOriginalKey(id, accountId: accountId, originals: originals))
            }
        }
        UserDefaults.standard.set(originals, forKey: vgLocalEditOriginalsKey)
    }
}

// MARK: VGRAM — 321: any message becomes a call message (missed, cancelled, declined, with a length, video) on this
// device only; "Restore" brings the original back
public func vgReplaceWithCallLocally(postbox: Postbox, accountId: PeerId? = nil, id: MessageId, discardReason: PhoneCallDiscardReason?, duration: Int32?, isVideo: Bool) -> Signal<Void, NoError> {
    return postbox.transaction { transaction -> Void in
        transaction.updateMessage(id, update: { current in
            vgRememberOriginal(current, accountId: accountId, includeMedia: true)
            let action = TelegramMediaAction(action: .phoneCall(callId: 0, discardReason: discardReason, duration: duration, isVideo: isVideo))
            return .update(vgStoreUpdate(current, text: "", entities: nil, media: [action]))
        })
    }
}

// MARK: VGRAM — 301: hide a message on this device only and bring it back later. Nothing is sent or deleted:
// the chat leaves the message out while its key is in this list.
private let vgHiddenMessagesKey = "vadogram.hiddenMessages"

public func vgHiddenMessageKeys() -> Set<String> {
    return Set(UserDefaults.standard.stringArray(forKey: vgHiddenMessagesKey) ?? [])
}

public func vgHiddenMessageKey(_ id: MessageId) -> String {
    return vgLocalEditKey(id)
}

public func vgHiddenMessageIds(peerId: PeerId) -> [MessageId] {
    let prefix = "\(peerId.toInt64()):"
    var result: [MessageId] = []
    for key in vgHiddenMessageKeys() where key.hasPrefix(prefix) {
        let parts = key.split(separator: ":")
        if parts.count == 3, let namespace = Int32(parts[1]), let id = Int32(parts[2]) {
            result.append(MessageId(peerId: peerId, namespace: namespace, id: id))
        }
    }
    return result
}

public func vgSetMessagesHiddenLocally(postbox: Postbox, ids: [MessageId], hidden: Bool) -> Signal<Void, NoError> {
    var keys = vgHiddenMessageKeys()
    for id in ids {
        if hidden {
            keys.insert(vgLocalEditKey(id))
        } else {
            keys.remove(vgLocalEditKey(id))
        }
    }
    UserDefaults.standard.set(Array(keys), forKey: vgHiddenMessagesKey)
    return postbox.transaction { transaction -> Void in
        // The same message stored again, so the open chat redraws without it (or with it back)
        for id in ids {
            transaction.updateMessage(id, update: { current in
                return .update(vgStoreUpdate(current, text: current.text, entities: current.textEntitiesAttribute))
            })
        }
    }
}

// MARK: VGRAM — 301 / 317: add messages that exist only on this device: one below another message, from the other
// person or from you, or the deleted messages of an imported chat back in their places
public struct VGLocalMessageDraft {
    public let authorId: PeerId?
    public let incoming: Bool
    public let text: String
    public let timestamp: Int32
    public let markedDeleted: Bool

    public init(authorId: PeerId?, incoming: Bool, text: String, timestamp: Int32, markedDeleted: Bool) {
        self.authorId = authorId
        self.incoming = incoming
        self.text = text
        self.timestamp = timestamp
        self.markedDeleted = markedDeleted
    }
}

public func vgAddMessagesLocally(postbox: Postbox, peerId: PeerId, threadId: Int64?, drafts: [VGLocalMessageDraft]) -> Signal<Void, NoError> {
    return postbox.transaction { transaction -> Void in
        var messages: [StoreMessage] = []
        for draft in drafts {
            var flags: StoreMessageFlags = []
            if draft.incoming {
                flags.insert(.Incoming)
            }
            var attributes: [MessageAttribute] = []
            if draft.markedDeleted {
                attributes.append(SGDeletedMessageAttribute(timestamp: draft.timestamp))
            }
            messages.append(StoreMessage(peerId: peerId, namespace: Namespaces.Message.Local, customStableId: nil, globallyUniqueId: Int64.random(in: 1 ... Int64.max), groupingKey: nil, threadId: threadId, timestamp: draft.timestamp, flags: flags, tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: draft.authorId, text: draft.text, attributes: attributes, media: []))
        }
        if !messages.isEmpty {
            let _ = transaction.addMessages(messages, location: .Random)
        }
    }
}
