import Foundation
import SGSimpleSettings // MARK: VGRAM
import Postbox
import SwiftSignalKit

// MARK: Swiftgram Mod — Deleted Messages Log: one list of the messages anti-revoke kept, newest
// first, across all chats. An entry is a snapshot (text, media kind, dates), so the log still
// reads after the message itself is gone; tapping one opens the message if it is still stored.
// Kept in a Postbox ordered item list, written in the transaction that marks the message deleted.
private let sgDeletedMessagesLogCollectionId: Int32 = 1000
// MARK: VGram — no limit by default ("vadogram.deletedLogLimit" = 0); the journal is cleared by hand
private func sgDeletedMessagesLogMaxCount() -> Int? {
    let value = UserDefaults.standard.integer(forKey: "vadogram.deletedLogLimit")
    return value > 0 ? value : nil
}
private let sgDeletedMessagesLogMaxTextLength = 4000

public struct SGDeletedMessageLogEntry: Codable, Equatable {
    public let messageId: MessageId
    public let authorId: PeerId?
    public let text: String
    /// "photo", "video", "round", "voice", "audio", "gif", "sticker", "file", "poll", "location",
    /// "contact", or "" for a text-only message.
    public let mediaKind: String
    public let date: Int32
    public let deletedDate: Int32

    init(messageId: MessageId, authorId: PeerId?, text: String, mediaKind: String, date: Int32, deletedDate: Int32) {
        self.messageId = messageId
        self.authorId = authorId
        self.text = text
        self.mediaKind = mediaKind
        self.date = date
        self.deletedDate = deletedDate
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: StringCodingKey.self)
        let peerId = PeerId(try container.decode(Int64.self, forKey: "p"))
        let namespace = try container.decode(Int32.self, forKey: "n")
        let id = try container.decode(Int32.self, forKey: "i")
        self.messageId = MessageId(peerId: peerId, namespace: namespace, id: id)
        let authorId = try container.decode(Int64.self, forKey: "a")
        self.authorId = authorId == 0 ? nil : PeerId(authorId)
        self.text = try container.decode(String.self, forKey: "t")
        self.mediaKind = try container.decode(String.self, forKey: "m")
        self.date = try container.decode(Int32.self, forKey: "d")
        self.deletedDate = try container.decode(Int32.self, forKey: "x")
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: StringCodingKey.self)
        try container.encode(self.messageId.peerId.toInt64(), forKey: "p")
        try container.encode(self.messageId.namespace, forKey: "n")
        try container.encode(self.messageId.id, forKey: "i")
        try container.encode(self.authorId?.toInt64() ?? 0, forKey: "a")
        try container.encode(self.text, forKey: "t")
        try container.encode(self.mediaKind, forKey: "m")
        try container.encode(self.date, forKey: "d")
        try container.encode(self.deletedDate, forKey: "x")
    }
}

public struct SGDeletedMessageLogItem: Equatable {
    public let entry: SGDeletedMessageLogEntry
    public let chat: EnginePeer?
    public let author: EnginePeer?
    /// MARK: VGRAM — the message is still kept in this account, so its chat in the journal can show it
    public var isKept: Bool = true
}

private func sgDeletedMessagesLogItemId(_ messageId: MessageId) -> MemoryBuffer {
    var peerIdValue: Int64 = messageId.peerId.toInt64()
    var namespaceValue: Int32 = messageId.namespace
    var idValue: Int32 = messageId.id
    let buffer = MemoryBuffer(memory: malloc(16)!, capacity: 16, length: 16, freeWhenDone: true)
    memcpy(buffer.memory, &peerIdValue, 8)
    memcpy(buffer.memory.advanced(by: 8), &namespaceValue, 4)
    memcpy(buffer.memory.advanced(by: 12), &idValue, 4)
    return buffer
}

private func sgDeletedMessageMediaKind(_ message: Message) -> String {
    for media in message.media {
        if media is TelegramMediaImage {
            return "photo"
        } else if let file = media as? TelegramMediaFile {
            if file.isInstantVideo {
                return "round"
            } else if file.isVoice {
                return "voice"
            } else if file.isSticker {
                return "sticker"
            } else if file.isAnimated {
                return "gif"
            } else if file.isVideo {
                return "video"
            } else if file.isMusic {
                return "audio"
            } else {
                return "file"
            }
        } else if media is TelegramMediaPoll {
            return "poll"
        } else if media is TelegramMediaMap {
            return "location"
        } else if media is TelegramMediaContact {
            return "contact"
        }
    }
    return ""
}

/// Records a message anti-revoke just kept. Service messages (joins, pins, …) are not logged.
func sgAddDeletedMessagesLogEntry(transaction: Transaction, message: Message, deletedDate: Int32) {
    if message.media.contains(where: { $0 is TelegramMediaAction }) {
        return
    }
    let entry = SGDeletedMessageLogEntry(
        messageId: message.id,
        authorId: message.author?.id,
        text: String(message.text.prefix(sgDeletedMessagesLogMaxTextLength)),
        mediaKind: sgDeletedMessageMediaKind(message),
        date: message.timestamp,
        deletedDate: deletedDate
    )
    if let contents = CodableEntry(entry) {
        transaction.addOrMoveToFirstPositionOrderedItemListItem(collectionId: sgDeletedMessagesLogCollectionId, item: OrderedItemListEntry(id: sgDeletedMessagesLogItemId(message.id), contents: contents), removeTailIfCountExceeds: sgDeletedMessagesLogMaxCount())
        vgNoteActivity()
        if message.flags.contains(.Incoming) {
            vgPostActivityEvent(kind: "deleted", message: message, text: message.text, oldText: "")
        }
    }
}

// MARK: VGram (95) — a message deleted while the app was closed that never reached the local database:
// its text is taken from the notification that was already on the screen.
func vgAddPushDeletedLogEntry(transaction: Transaction, id: MessageId, text: String, date: Int32, deletedDate: Int32) {
    let entry = SGDeletedMessageLogEntry(
        messageId: id,
        authorId: nil,
        text: String(text.prefix(sgDeletedMessagesLogMaxTextLength)),
        mediaKind: "",
        date: date,
        deletedDate: deletedDate
    )
    if let contents = CodableEntry(entry) {
        transaction.addOrMoveToFirstPositionOrderedItemListItem(collectionId: sgDeletedMessagesLogCollectionId, item: OrderedItemListEntry(id: sgDeletedMessagesLogItemId(id), contents: contents), removeTailIfCountExceeds: sgDeletedMessagesLogMaxCount())
        vgNoteActivity()
    }
}

// MARK: VGram — a timed or view-once photo or video that expired is kept and goes into the bin as "expired".
public func vgKeepExpiredMediaEnabled() -> Bool {
    return (UserDefaults.standard.object(forKey: "vadogram.keepExpiredMedia") as? Bool) ?? true
}

public func vgKeepExpiredStoriesEnabled() -> Bool {
    return (UserDefaults.standard.object(forKey: "vadogram.keepExpiredStories") as? Bool) ?? true
}

func vgAddExpiredMediaLogEntry(transaction: Transaction, message: Message, expiredDate: Int32, kind kindOverride: String? = nil) {
    let kind = kindOverride ?? sgDeletedMessageMediaKind(message)
    let entry = SGDeletedMessageLogEntry(
        messageId: message.id,
        authorId: message.author?.id,
        text: String(message.text.prefix(sgDeletedMessagesLogMaxTextLength)),
        mediaKind: "expired_" + (kind.isEmpty ? "file" : kind),
        date: message.timestamp,
        deletedDate: expiredDate
    )
    if let contents = CodableEntry(entry) {
        transaction.addOrMoveToFirstPositionOrderedItemListItem(collectionId: sgDeletedMessagesLogCollectionId, item: OrderedItemListEntry(id: sgDeletedMessagesLogItemId(message.id), contents: contents), removeTailIfCountExceeds: sgDeletedMessagesLogMaxCount())
        vgNoteActivity()
    }
}

/// The log, newest first, with each entry's chat and author resolved. Updates live.
public func sgDeletedMessagesLog(account: Account) -> Signal<[SGDeletedMessageLogItem], NoError> {
    let postbox = account.postbox
    let key: PostboxViewKey = .orderedItemList(id: sgDeletedMessagesLogCollectionId)
    return postbox.combinedView(keys: [key])
    |> map { views -> [SGDeletedMessageLogEntry] in
        guard let view = views.views[key] as? OrderedItemListView else {
            return []
        }
        return view.items.compactMap { $0.contents.get(SGDeletedMessageLogEntry.self) }
    }
    |> distinctUntilChanged
    |> mapToSignal { entries -> Signal<[SGDeletedMessageLogItem], NoError> in
        return postbox.transaction { transaction -> [SGDeletedMessageLogItem] in
            return entries.map { entry in
                let chat = transaction.getPeer(entry.messageId.peerId).flatMap { EnginePeer($0) }
                let author = entry.authorId.flatMap { transaction.getPeer($0) }.flatMap { EnginePeer($0) }
                // MARK: VGRAM — an entry whose message is gone opened as an empty chat; it is left out of the chat rows
                return SGDeletedMessageLogItem(entry: entry, chat: chat, author: author, isKept: transaction.getMessage(entry.messageId) != nil)
            }
        }
    }
}

/// Empties the log. The kept messages themselves stay in their chats.
public func sgClearDeletedMessagesLog(account: Account) -> Signal<Never, NoError> {
    return account.postbox.transaction { transaction -> Void in
        transaction.replaceOrderedItemListItems(collectionId: sgDeletedMessagesLogCollectionId, items: [])
    }
    |> ignoreValues
}

// MARK: VGram — "Deleted and edited": edits of incoming messages are logged too (in UserDefaults, newest first),
// and the chat list header shows a dot while there is something newer than the last time the list was opened.
public let vgActivityLogChangedNotification = Notification.Name("vadogram.activityLogChanged")
/// MARK: VGram — one deletion or edit of someone else's message, for a local notification. userInfo: "kind"
/// ("deleted" or "edited"), "chat", "author" (titles), "peerId" (Int64), "text", "oldText", "media".
public let vgActivityEventNotification = Notification.Name("vadogram.activityEvent")

func vgPostActivityEvent(kind: String, message: Message, text: String, oldText: String) {
    let chatTitle = message.peers[message.id.peerId]?.debugDisplayTitle ?? ""
    let authorTitle = message.author?.debugDisplayTitle ?? ""
    let info: [String: Any] = [
        "kind": kind,
        "chat": chatTitle,
        "author": authorTitle,
        "peerId": message.id.peerId.toInt64(),
        "isPrivate": message.id.peerId.namespace == Namespaces.Peer.CloudUser,
        "text": String(text.prefix(300)),
        "oldText": String(oldText.prefix(300)),
        "media": sgDeletedMessageMediaKind(message)
    ]
    DispatchQueue.main.async {
        NotificationCenter.default.post(name: vgActivityEventNotification, object: nil, userInfo: info)
    }
}
private let vgEditLogKey = "vadogram.editLog"
private let vgEditLogMaxCount = 10000

public struct VGEditLogEntry: Equatable {
    public let messageId: MessageId
    public let authorId: PeerId?
    public let oldText: String
    public let newText: String
    public let date: Int32
}

public struct VGEditLogItem: Equatable {
    public let entry: VGEditLogEntry
    public let chat: EnginePeer?
    public let author: EnginePeer?
}

func vgNoteActivity() {
    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "vadogram.activityLastAt")
    DispatchQueue.main.async {
        NotificationCenter.default.post(name: vgActivityLogChangedNotification, object: nil)
    }
}

func vgAddEditLogEntry(messageId: MessageId, authorId: PeerId?, oldText: String, newText: String) {
    let date = Int32(Date().timeIntervalSince1970)
    var list = UserDefaults.standard.array(forKey: vgEditLogKey) as? [[String: Any]] ?? []
    list.insert([
        "p": messageId.peerId.toInt64(),
        "n": messageId.namespace,
        "i": messageId.id,
        "a": authorId?.toInt64() ?? 0,
        "o": String(oldText.prefix(2000)),
        "t": String(newText.prefix(2000)),
        "d": date
    ], at: 0)
    // Edits live in UserDefaults, so even "no limit" keeps the newest 10 000 to stay quick to read.
    let limit = sgDeletedMessagesLogMaxCount().map { min($0, vgEditLogMaxCount) } ?? vgEditLogMaxCount
    if list.count > limit {
        list.removeLast(list.count - limit)
    }
    UserDefaults.standard.set(list, forKey: vgEditLogKey)
    vgNoteActivity()
}

public func vgEditLogEntries() -> [VGEditLogEntry] {
    let list = UserDefaults.standard.array(forKey: vgEditLogKey) as? [[String: Any]] ?? []
    return list.compactMap { item in
        guard let peer = (item["p"] as? NSNumber)?.int64Value, let namespace = (item["n"] as? NSNumber)?.int32Value, let id = (item["i"] as? NSNumber)?.int32Value else {
            return nil
        }
        let author = (item["a"] as? NSNumber)?.int64Value ?? 0
        return VGEditLogEntry(messageId: MessageId(peerId: PeerId(peer), namespace: namespace, id: id), authorId: author == 0 ? nil : PeerId(author), oldText: item["o"] as? String ?? "", newText: item["t"] as? String ?? "", date: (item["d"] as? NSNumber)?.int32Value ?? 0)
    }
}

public func vgClearEditLog() {
    UserDefaults.standard.removeObject(forKey: vgEditLogKey)
    DispatchQueue.main.async {
        NotificationCenter.default.post(name: vgActivityLogChangedNotification, object: nil)
    }
}

/// The edit log with chats and authors resolved; updates when something new is logged.
public func vgEditLog(account: Account) -> Signal<[VGEditLogItem], NoError> {
    let postbox = account.postbox
    let changes = Signal<[VGEditLogEntry], NoError> { subscriber in
        subscriber.putNext(vgEditLogEntries())
        let observer = NotificationCenter.default.addObserver(forName: vgActivityLogChangedNotification, object: nil, queue: .main, using: { _ in
            subscriber.putNext(vgEditLogEntries())
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    return changes
    |> distinctUntilChanged
    |> mapToSignal { entries -> Signal<[VGEditLogItem], NoError> in
        return postbox.transaction { transaction -> [VGEditLogItem] in
            // MARK: VGRAM — edits are kept in one list for all accounts; each account shows only the ones whose message
            // is in its own chats
            // MARK: VGRAM — message ids repeat between accounts (a chat with the same person has its own numbering in each
            // account), so an edit belongs to this account only when this account's copy of the message carries it
            return entries.filter { entry in
                guard let message = transaction.getMessage(entry.messageId) else {
                    return false
                }
                if message.text == entry.newText {
                    return true
                }
                if let history = message.attributes.first(where: { $0 is SGEditHistoryAttribute }) as? SGEditHistoryAttribute {
                    return history.entries.contains(where: { $0.text == entry.oldText })
                }
                return false
            }.map { entry in
                let chat = transaction.getPeer(entry.messageId.peerId).flatMap { EnginePeer($0) }
                let author = entry.authorId.flatMap { transaction.getPeer($0) }.flatMap { EnginePeer($0) }
                return VGEditLogItem(entry: entry, chat: chat, author: author)
            }
        }
    }
}

/// True while something was deleted or edited after the list was last opened.
public func vgActivityHasUnseen() -> Bool {
    let last = UserDefaults.standard.double(forKey: "vadogram.activityLastAt")
    let seen = UserDefaults.standard.double(forKey: "vadogram.activitySeenAt")
    return last > seen
}

public func vgMarkActivitySeen() {
    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "vadogram.activitySeenAt")
    NotificationCenter.default.post(name: vgActivityLogChangedNotification, object: nil)
}

// MARK: VGram — clear the journal for one chat, or take single messages out of it. Kept copies stay in their chats.
public func vgRemoveFromActivityLog(account: Account, peerId: PeerId?, messageIds: [MessageId]) -> Signal<Never, NoError> {
    let idSet = Set(messageIds)
    let edits = UserDefaults.standard.array(forKey: vgEditLogKey) as? [[String: Any]] ?? []
    let keptEdits = edits.filter { item in
        guard let peer = (item["p"] as? NSNumber)?.int64Value, let namespace = (item["n"] as? NSNumber)?.int32Value, let id = (item["i"] as? NSNumber)?.int32Value else {
            return true
        }
        let messageId = MessageId(peerId: PeerId(peer), namespace: namespace, id: id)
        if let peerId, messageId.peerId == peerId {
            return false
        }
        return !idSet.contains(messageId)
    }
    if keptEdits.count != edits.count {
        UserDefaults.standard.set(keptEdits, forKey: vgEditLogKey)
    }
    return account.postbox.transaction { transaction -> Void in
        let items = transaction.getOrderedListItems(collectionId: sgDeletedMessagesLogCollectionId)
        var kept: [OrderedItemListEntry] = []
        for item in items {
            if let entry = item.contents.get(SGDeletedMessageLogEntry.self) {
                if let peerId, entry.messageId.peerId == peerId {
                    continue
                }
                if idSet.contains(entry.messageId) {
                    continue
                }
            }
            kept.append(item)
        }
        if kept.count != items.count {
            transaction.replaceOrderedItemListItems(collectionId: sgDeletedMessagesLogCollectionId, items: kept)
        }
    }
    |> afterCompleted {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: vgActivityLogChangedNotification, object: nil)
        }
    }
    |> ignoreValues
}

// MARK: VGram — "who read my messages" watch list: chats picked from the chat's avatar menu
public let vgReadWatchKey = "vadogram.readWatch"

public func vgReadWatchContains(_ peerId: PeerId) -> Bool {
    let list = UserDefaults.standard.array(forKey: vgReadWatchKey) as? [NSNumber] ?? []
    let value = peerId.toInt64()
    return list.contains(where: { $0.int64Value == value })
}

public func vgReadWatchToggle(_ peerId: PeerId) -> Bool {
    var list = UserDefaults.standard.array(forKey: vgReadWatchKey) as? [NSNumber] ?? []
    let value = peerId.toInt64()
    let isOn: Bool
    if let index = list.firstIndex(where: { $0.int64Value == value }) {
        list.remove(at: index)
        isOn = false
    } else {
        list.append(NSNumber(value: value))
        isOn = true
    }
    UserDefaults.standard.set(list, forKey: vgReadWatchKey)
    return isOn
}

func vgPostReadEvent(peerId: PeerId, title: String) {
    let info: [String: Any] = [
        "kind": "read",
        "chat": title,
        "author": "",
        "peerId": peerId.toInt64(),
        "isPrivate": peerId.namespace == Namespaces.Peer.CloudUser,
        "text": "",
        "oldText": "",
        "media": ""
    ]
    DispatchQueue.main.async {
        NotificationCenter.default.post(name: vgActivityEventNotification, object: nil, userInfo: info)
    }
}

// MARK: VGRAM — when a whole chat is deleted or cleared by you, or you leave a group or channel, its messages go
// into the «Удалённые» journal first (item 202, a switch in the settings). Up to the last 3000 messages of the chat.
func vgLogWholeChatBeforeRemoval(transaction: Transaction, peerId: PeerId, threadId: Int64? = nil, minTimestamp: Int32? = nil, maxTimestamp: Int32? = nil) {
    guard SGSimpleSettings.shared.keepDeletedMessages, (UserDefaults.standard.object(forKey: "vadogram.keepDeletedChats") as? Bool) ?? true else {
        return
    }
    guard peerId.namespace == Namespaces.Peer.CloudUser || peerId.namespace == Namespaces.Peer.CloudGroup || peerId.namespace == Namespaces.Peer.CloudChannel else {
        return
    }
    var messages: [Message] = []
    transaction.withAllMessages(peerId: peerId, namespace: Namespaces.Message.Cloud, { message in
        if let threadId, message.threadId != threadId {
            return true
        }
        if let minTimestamp, message.timestamp < minTimestamp {
            return true
        }
        if let maxTimestamp, message.timestamp > maxTimestamp {
            return true
        }
        if message.media.contains(where: { $0 is TelegramMediaAction }) || message.attributes.contains(where: { $0 is SGDeletedMessageAttribute }) {
            return true
        }
        messages.append(message)
        return true
    })
    if messages.isEmpty {
        return
    }
    messages.sort(by: { $0.timestamp < $1.timestamp })
    let deletedDate = Int32(CFAbsoluteTimeGetCurrent() + NSTimeIntervalSince1970)
    for message in messages.suffix(3000) {
        let entry = SGDeletedMessageLogEntry(
            messageId: message.id,
            authorId: message.author?.id,
            text: String(message.text.prefix(sgDeletedMessagesLogMaxTextLength)),
            mediaKind: sgDeletedMessageMediaKind(message),
            date: message.timestamp,
            deletedDate: deletedDate
        )
        if let contents = CodableEntry(entry) {
            transaction.addOrMoveToFirstPositionOrderedItemListItem(collectionId: sgDeletedMessagesLogCollectionId, item: OrderedItemListEntry(id: sgDeletedMessagesLogItemId(message.id), contents: contents), removeTailIfCountExceeds: sgDeletedMessagesLogMaxCount())
        }
    }
    vgNoteActivity()
}


// MARK: VGram — a story kept as a local message in the author's chat and logged: an expired one as «Истекло: История»,
// one its author deleted (item 249) as a deleted story.
func vgKeepStoryInChat(transaction: Transaction, peerId: PeerId, item: Stories.Item, media: Media, header: String, date: Int32, deleted: Bool) {
    // MARK: VGRAM — with «Спрятать следы мода» on, no marked story goes into the chat: it would show in the chat list
    if UserDefaults.standard.bool(forKey: "vadogram.hideModButton") {
        return
    }
    // item 277: a story is kept once, whichever way it went (deleted, hidden, blocked, expired)
    let keptKey = "\(peerId.toInt64()).\(item.id)"
    var kept = UserDefaults.standard.stringArray(forKey: "vadogram.keptStoryKeys") ?? []
    if kept.contains(keptKey) {
        return
    }
    kept.append(keptKey)
    if kept.count > 3000 {
        kept.removeFirst(kept.count - 3000)
    }
    UserDefaults.standard.set(kept, forKey: "vadogram.keptStoryKeys")
    let globallyUniqueId = Int64.random(in: Int64.min ... Int64.max)
    let text = item.text.isEmpty ? header : header + "\n" + item.text
    // MARK: VGRAM — item 315: the mark («Удалённая история», «Истёкшая история») is set apart as a quote; the story's own
    // caption stays plain under it, with its own formatting
    var entities: [MessageTextEntity] = [MessageTextEntity(range: 0 ..< (header as NSString).length, type: .BlockQuote(isCollapsed: false))]
    let captionOffset = (header as NSString).length + 1
    if !item.text.isEmpty {
        for entity in item.entities {
            entities.append(MessageTextEntity(range: (entity.range.lowerBound + captionOffset) ..< (entity.range.upperBound + captionOffset), type: entity.type))
        }
    }
    let storeMessage = StoreMessage(id: .Partial(peerId, Namespaces.Message.Local), customStableId: nil, globallyUniqueId: globallyUniqueId, groupingKey: nil, threadId: nil, timestamp: item.timestamp, flags: [.Incoming], tags: [], globalTags: [], localTags: [], forwardInfo: nil, authorId: item.authorId ?? peerId, text: text, attributes: [TextEntitiesMessageAttribute(entities: entities)], media: [media])
    let added = transaction.addMessages([storeMessage], location: .Random)
    // A kept story is not news: it must not make the chat unread (item 250)
    vgClearLocalNamespaceUnread(transaction: transaction, peerId: peerId)
    guard let messageId = added[globallyUniqueId], let message = transaction.getMessage(messageId) else {
        return
    }
    if deleted {
        sgAddDeletedMessagesLogEntry(transaction: transaction, message: message, deletedDate: date)
    } else {
        vgAddExpiredMediaLogEntry(transaction: transaction, message: message, expiredDate: date, kind: "story")
    }
}

/// MARK: VGram — item 249: someone else's story that its author deleted, if this phone had loaded it.
func vgKeepDeletedStory(transaction: Transaction, peerId: PeerId, storyId: Int32) {
    guard UserDefaults.standard.bool(forKey: "vadogram.keepDeletedStories") else {
        return
    }
    guard peerId.namespace == Namespaces.Peer.CloudUser || peerId.namespace == Namespaces.Peer.CloudChannel, transaction.getPeer(peerId) != nil else {
        return
    }
    for entry in transaction.getStoryItems(peerId: peerId) where entry.id == storyId {
        guard case let .item(item)? = entry.value.get(Stories.StoredItem.self), !item.isMy, !item.isLiveStream, let media = item.media, media is TelegramMediaImage || media is TelegramMediaFile else {
            continue
        }
        let header = vgTelegramLanguageRu() ? "Удалённая история" : "Deleted story"
        vgKeepStoryInChat(transaction: transaction, peerId: peerId, item: item, media: media, header: header, date: Int32(Date().timeIntervalSince1970), deleted: true)
    }
}


/// MARK: VGram — item 277: someone else's stories that vanish before their 24 hours end (they blocked you, hid their
/// stories from you, or deleted them) are kept in your chat with them and in the deleted log, if this phone had loaded
/// them. On by default; «Сохранять истории, если заблокировали».
public func vgRegisterVanishedStoriesHook() {
    if Transaction.vgStoryItemsWillReplace != nil {
        return
    }
    Transaction.vgStoryItemsWillReplace = { transaction, peerId, old, new in
        guard (UserDefaults.standard.object(forKey: "vadogram.keepHiddenStories") as? Bool) ?? true else {
            return
        }
        guard peerId.namespace == Namespaces.Peer.CloudUser || peerId.namespace == Namespaces.Peer.CloudChannel, !old.isEmpty else {
            return
        }
        let newIds = Set(new.map { $0.id })
        let now = Int32(Date().timeIntervalSince1970)
        let vanished = old.filter { !newIds.contains($0.id) && ($0.expirationTimestamp ?? 0) > now + 30 }
        if vanished.isEmpty || transaction.getPeer(peerId) == nil {
            return
        }
        let ru = vgTelegramLanguageRu()
        let header = ru ? "История пропала раньше срока (заблокировали, скрыли или удалили)" : "Story gone early (blocked, hidden or deleted)"
        for entry in vanished {
            guard case let .item(item)? = entry.value.get(Stories.StoredItem.self), !item.isMy, !item.isLiveStream, let media = item.media, media is TelegramMediaImage || media is TelegramMediaFile else {
                continue
            }
            vgKeepStoryInChat(transaction: transaction, peerId: peerId, item: item, media: media, header: header, date: now, deleted: true)
        }
    }
}

// MARK: VGRAM — item 308: the messages the journal keeps, so clearing the cache leaves their photos, videos, rounds
// and files in place
func vgKeptDeletedMessages(postbox: Postbox) -> Signal<[Message], NoError> {
    return postbox.transaction { transaction -> [Message] in
        var result: [Message] = []
        for item in transaction.getOrderedListItems(collectionId: sgDeletedMessagesLogCollectionId) {
            if let entry = item.contents.get(SGDeletedMessageLogEntry.self), let message = transaction.getMessage(entry.messageId) {
                result.append(message)
            }
        }
        return result
    }
}


// MARK: VGRAM — Telegram's own language (saved by the app at launch), not the phone's: the phone can be in English
// while Telegram is in Russian
public func vgTelegramLanguageRu() -> Bool {
    if let value = UserDefaults.standard.object(forKey: "vadogram.langRu") as? Bool {
        return value
    }
    return Locale.preferredLanguages.contains(where: { $0.hasPrefix("ru") })
}
