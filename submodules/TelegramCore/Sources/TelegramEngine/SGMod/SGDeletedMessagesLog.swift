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

public struct SGDeletedMessageLogEntry: Codable, Equatable {
    public let messageId: MessageId
    public let authorId: PeerId?
    public let text: String
    /// "photo", "video", "round", "voice", "audio", "gif", "sticker", "file", "poll", "location",
    /// "contact", or "" for a text-only message.
    public let mediaKind: String
    public let date: Int32
    public let deletedDate: Int32
    public let chatTitle: String
    public let authorTitle: String

    init(messageId: MessageId, authorId: PeerId?, text: String, mediaKind: String, date: Int32, deletedDate: Int32, chatTitle: String = "", authorTitle: String = "") {
        self.messageId = messageId
        self.authorId = authorId
        self.text = text
        self.mediaKind = mediaKind
        self.date = date
        self.deletedDate = deletedDate
        self.chatTitle = chatTitle
        self.authorTitle = authorTitle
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
        self.chatTitle = (try? container.decode(String.self, forKey: "c")) ?? ""
        self.authorTitle = (try? container.decode(String.self, forKey: "u")) ?? ""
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
        try container.encode(self.chatTitle, forKey: "c")
        try container.encode(self.authorTitle, forKey: "u")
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
        text: message.text,
        mediaKind: sgDeletedMessageMediaKind(message),
        date: message.timestamp,
        deletedDate: deletedDate,
        chatTitle: message.peers[message.id.peerId]?.debugDisplayTitle ?? "",
        authorTitle: message.author?.debugDisplayTitle ?? ""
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
func vgAddPushDeletedLogEntry(transaction: Transaction, id: MessageId, text: String, date: Int32, deletedDate: Int32, chatTitle: String = "") {
    // A late push must never replace a complete snapshot with notification text.
    guard transaction.getOrderedItemListItem(collectionId: sgDeletedMessagesLogCollectionId, itemId: sgDeletedMessagesLogItemId(id)) == nil else { return }
    let entry = SGDeletedMessageLogEntry(
        messageId: id,
        authorId: nil,
        text: text,
        mediaKind: "",
        date: date,
        deletedDate: deletedDate,
        chatTitle: chatTitle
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
        text: message.text,
        mediaKind: "expired_" + (kind.isEmpty ? "file" : kind),
        date: message.timestamp,
        deletedDate: expiredDate,
        chatTitle: message.peers[message.id.peerId]?.debugDisplayTitle ?? "",
        authorTitle: message.author?.debugDisplayTitle ?? ""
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
                // The original is optional and is used only to offer native media playback.
                return SGDeletedMessageLogItem(entry: entry, chat: chat, author: author, isKept: transaction.messageExists(id: entry.messageId))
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

// MARK: VGram — "Deleted and edited": edits are stored alongside the account’s deleted snapshots,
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
private let vgRevisionCollection: Int32 = 0x56474544
private let vgRevisionMigration: Int32 = 0x56474D31

public struct VGEditLogEntry: Equatable {
    public let revisionId: String
    public let chatTitle: String
    public let authorTitle: String
    public let messageId: MessageId
    public let authorId: PeerId?
    public let oldText: String
    public let newText: String
    public let date: Int32
}

public struct VGEditLogItem: Equatable {
    public let entry: VGEditLogEntry
    public let isKept: Bool
    public let chat: EnginePeer?
    public let author: EnginePeer?
}

func vgNoteActivity() {
    UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "vadogram.activityLastAt")
    DispatchQueue.main.async {
        NotificationCenter.default.post(name: vgActivityLogChangedNotification, object: nil)
    }
}

// The Postbox owning the server update also owns the archive. The same message can
// have several revisions within a second. Each gets a persistent independent key.
private struct VGStoredRevision: Codable {
    let uuid: String
    let peer: Int64
    let namespace: Int32
    let number: Int32
    let author: Int64
    let before: String
    let after: String
    let timestamp: Int32
    let chatTitle: String
    let authorTitle: String

    var entry: VGEditLogEntry {
        let id = MessageId(peerId: PeerId(peer), namespace: namespace, id: number)
        return VGEditLogEntry(revisionId: uuid, chatTitle: chatTitle, authorTitle: authorTitle, messageId: id,
                              authorId: author == 0 ? nil : PeerId(author), oldText: before, newText: after, date: timestamp)
    }

    static func key(_ uuid: String) -> MemoryBuffer? {
        guard var key = UUID(uuidString: uuid)?.uuid else { return nil }
        let buffer = MemoryBuffer(memory: malloc(16)!, capacity: 16, length: 16, freeWhenDone: true)
        withUnsafeBytes(of: &key) { bytes in
            buffer.memory.copyMemory(from: bytes.baseAddress!, byteCount: 16)
        }
        return buffer
    }

    func item() -> OrderedItemListEntry? {
        guard let contents = CodableEntry(self), let buffer = Self.key(uuid) else { return nil }
        return OrderedItemListEntry(id: buffer, contents: contents)
    }
}

func vgAddEditLogEntry(transaction: Transaction, previous: Message, newText: String, date: Int32) {
    let id = previous.id
    guard previous.text != newText, previous.flags.contains(.Incoming), SGSimpleSettings.shared.saveEditHistory else { return }
    let row = VGStoredRevision(uuid: UUID().uuidString, peer: id.peerId.toInt64(), namespace: id.namespace,
        number: id.id, author: previous.author?.id.toInt64() ?? 0, before: previous.text, after: newText,
        timestamp: date, chatTitle: previous.peers[id.peerId]?.debugDisplayTitle ?? "", authorTitle: previous.author?.debugDisplayTitle ?? "")
    guard let item = row.item() else { return }
    transaction.addOrMoveToFirstPositionOrderedItemListItem(collectionId: vgRevisionCollection, item: item, removeTailIfCountExceeds: sgDeletedMessagesLogMaxCount())
    vgNoteActivity()
}

private struct VGRevisionMigrationStamp: Codable {
    let version: Int32
}

private func vgMarkMigrated(_ transaction: Transaction) {
    guard let data = CodableEntry(VGRevisionMigrationStamp(version: 1)) else { return }
    let id = MessageId(peerId: PeerId(Int64(0)), namespace: 0, id: 1)
    transaction.replaceOrderedItemListItems(collectionId: vgRevisionMigration, items: [OrderedItemListEntry(id: sgDeletedMessagesLogItemId(id), contents: data)])
}

// Old preferences did not store the account. Only accept versions corroborated by
// this account's own message history. Leave unverified rows out of other accounts.
private func vgMigrateEdits(_ transaction: Transaction) {
    guard transaction.getOrderedListItems(collectionId: vgRevisionMigration).isEmpty else { return }
    let legacy = UserDefaults.standard.array(forKey: vgEditLogKey) as? [[String: Any]] ?? []
    var migrated: [OrderedItemListEntry] = []
    // Legacy rows are newest first. A verified revision also authenticates its
    // predecessor if the text, author and full message identity all line up.
    var priorText: [MessageId: (author: Int64, text: String)] = [:]
    for row in legacy {
        guard let peer = (row["p"] as? NSNumber)?.int64Value,
              let namespace = (row["n"] as? NSNumber)?.int32Value,
              let number = (row["i"] as? NSNumber)?.int32Value,
              let before = row["o"] as? String, let after = row["t"] as? String,
              let stamp = (row["d"] as? NSNumber)?.int32Value else { continue }
        let id = MessageId(peerId: PeerId(peer), namespace: namespace, id: number)
        let author = (row["a"] as? NSNumber)?.int64Value ?? 0
        let live = transaction.getMessage(id)
        let snapshot = transaction.getOrderedItemListItem(collectionId: sgDeletedMessagesLogCollectionId, itemId: sgDeletedMessagesLogItemId(id))?.contents.get(SGDeletedMessageLogEntry.self)
        let authorId = live?.author?.id ?? snapshot?.authorId
        guard author == 0 || authorId?.toInt64() == author else { continue }
        let history = live?.attributes.first(where: { $0 is SGEditHistoryAttribute }) as? SGEditHistoryAttribute
        let matchesHistory = history?.entries.contains(where: { String($0.text.prefix(2000)) == before }) ?? false
        let current = live?.text ?? snapshot?.text
        let matchesText = !after.isEmpty && current.map { String($0.prefix(2000)) == after } == true
        let followsVerifiedEdit = !after.isEmpty && priorText[id]?.author == author && priorText[id]?.text == after
        guard matchesHistory || matchesText || followsVerifiedEdit else { continue }
        priorText[id] = (author, before)
        let value = VGStoredRevision(uuid: UUID().uuidString, peer: peer, namespace: namespace, number: number,
            author: author, before: before, after: after, timestamp: stamp,
            chatTitle: live?.peers[id.peerId]?.debugDisplayTitle ?? snapshot?.chatTitle ?? "",
            authorTitle: live?.author?.debugDisplayTitle ?? snapshot?.authorTitle ?? "")
        if let item = value.item() { migrated.append(item) }
    }
    if !migrated.isEmpty {
        var all = transaction.getOrderedListItems(collectionId: vgRevisionCollection)
        all.append(contentsOf: migrated)
        if let limit = sgDeletedMessagesLogMaxCount(), all.count > limit { all.removeLast(all.count - limit) }
        transaction.replaceOrderedItemListItems(collectionId: vgRevisionCollection, items: all)
    }
    vgMarkMigrated(transaction)
}

public func vgEditLog(account: Account) -> Signal<[VGEditLogItem], NoError> {
    let postbox = account.postbox
    let key: PostboxViewKey = .orderedItemList(id: vgRevisionCollection)
    return postbox.transaction { transaction -> Bool in
        vgMigrateEdits(transaction)
        return true
    }
    |> mapToSignal { _ in postbox.combinedView(keys: [key]) }
    |> map { views -> [VGEditLogEntry] in
        guard let view = views.views[key] as? OrderedItemListView else { return [] }
        return view.items.compactMap { $0.contents.get(VGStoredRevision.self)?.entry }
    }
    |> distinctUntilChanged
    |> mapToSignal { entries -> Signal<[VGEditLogItem], NoError> in
        return postbox.transaction { transaction -> [VGEditLogItem] in
            return entries.map { entry in
                let chat = transaction.getPeer(entry.messageId.peerId).flatMap { EnginePeer($0) }
                let author = entry.authorId.flatMap { transaction.getPeer($0) }.flatMap { EnginePeer($0) }
                return VGEditLogItem(entry: entry, isKept: transaction.messageExists(id: entry.messageId), chat: chat, author: author)
            }
        }
    }
}

// A deletion and every edit have independent identities, even within one second.
public func vgRemoveJournalEntry(account: Account, id: MessageId, revision: String?) -> Signal<Never, NoError> {
    return account.postbox.transaction { transaction -> Void in
        if let revision {
            guard let key = VGStoredRevision.key(revision),
                  let item = transaction.getOrderedItemListItem(collectionId: vgRevisionCollection, itemId: key),
                  let stored = item.contents.get(VGStoredRevision.self), stored.entry.messageId == id else { return }
            transaction.removeOrderedItemListItem(collectionId: vgRevisionCollection, itemId: key)
        } else {
            transaction.removeOrderedItemListItem(collectionId: sgDeletedMessagesLogCollectionId, itemId: sgDeletedMessagesLogItemId(id))
        }
    }
    |> ignoreValues
}

public func vgClearActivityLog(account: Account) -> Signal<Never, NoError> {
    return account.postbox.transaction { transaction -> Void in
        transaction.replaceOrderedItemListItems(collectionId: sgDeletedMessagesLogCollectionId, items: [])
        transaction.replaceOrderedItemListItems(collectionId: vgRevisionCollection, items: [])
        vgMarkMigrated(transaction)
    }
    |> ignoreValues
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
    return account.postbox.transaction { transaction -> Void in
        vgMigrateEdits(transaction)
        let edits = transaction.getOrderedListItems(collectionId: vgRevisionCollection)
        let retained = edits.filter { item in
            guard let entry = item.contents.get(VGStoredRevision.self)?.entry else { return true }
            if let peerId, entry.messageId.peerId == peerId { return false }
            return !idSet.contains(entry.messageId)
        }
        if retained.count != edits.count {
            transaction.replaceOrderedItemListItems(collectionId: vgRevisionCollection, items: retained)
        }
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
// into the «Удалённые» journal first (item 202, a switch in the settings). Batch the writes so the ordered index is rebuilt only once.
func vgLogWholeChatBeforeRemoval(transaction: Transaction, peerId: PeerId, threadId: Int64? = nil, minTimestamp: Int32? = nil, maxTimestamp: Int32? = nil) {
    if threadId == nil, minTimestamp == nil, maxTimestamp == nil, AyuGramNotificationRules.current.chatDeletedAlerts {
        let title = transaction.getPeer(peerId)?.debugDisplayTitle ?? ""
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: vgActivityEventNotification, object: nil, userInfo: [
                "kind": "removedChat", "peerId": peerId.toInt64(), "chat": title, "isPrivate": peerId.namespace == Namespaces.Peer.CloudUser
            ])
        }
    }
    guard SGSimpleSettings.shared.keepDeletedMessages, (UserDefaults.standard.object(forKey: "vadogram.keepDeletedChats") as? Bool) ?? true else {
        return
    }
    guard peerId.namespace == Namespaces.Peer.CloudUser || peerId.namespace == Namespaces.Peer.CloudGroup || peerId.namespace == Namespaces.Peer.CloudChannel else {
        return
    }
    var batch: [(Int32, Int32, OrderedItemListEntry)] = []
    let deletedDate = Int32(Date().timeIntervalSince1970)
    let title = transaction.getPeer(peerId)?.debugDisplayTitle ?? ""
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
        let entry = SGDeletedMessageLogEntry(messageId: message.id, authorId: message.author?.id,
            text: message.text, mediaKind: sgDeletedMessageMediaKind(message), date: message.timestamp,
            deletedDate: deletedDate, chatTitle: title, authorTitle: message.author?.debugDisplayTitle ?? "")
        if let contents = CodableEntry(entry) {
            let item = OrderedItemListEntry(id: sgDeletedMessagesLogItemId(message.id), contents: contents)
            batch.append((message.timestamp, message.id.id, item))
        }
        return true
    })
    guard !batch.isEmpty else { return }
    batch.sort { $0.0 == $1.0 ? $0.1 > $1.1 : $0.0 > $1.0 }
    let old = transaction.getOrderedListItems(collectionId: sgDeletedMessagesLogCollectionId)
    var seen = Set<Data>()
    var merged: [OrderedItemListEntry] = []
    let limit = sgDeletedMessagesLogMaxCount() ?? Int.max
    for (_, _, item) in batch {
        if merged.count == limit { break }
        if seen.insert(item.id.makeData()).inserted { merged.append(item) }
    }
    for item in old {
        if merged.count == limit { break }
        if seen.insert(item.id.makeData()).inserted { merged.append(item) }
    }
    transaction.replaceOrderedItemListItems(collectionId: sgDeletedMessagesLogCollectionId, items: merged)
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
