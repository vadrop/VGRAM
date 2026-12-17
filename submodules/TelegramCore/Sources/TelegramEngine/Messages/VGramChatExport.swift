import Foundation
import Postbox
import SwiftSignalKit

// MARK: VGRAM — chat export. Nothing here is sent anywhere: the text and files are handed to the app, which shows
// the share sheet.
// - vgExportChatText: every message kept on this phone, oldest first, with the date, the author, the
//   text and what media it had. Kept deleted messages are marked; with onlyDeleted the file holds only them.
// - vgExportMessagesText: the same for the messages picked in the chat (item 268).
// - vgLoadFullHistory: asks Telegram for the whole history of the chat, 100 messages at a time, so an export holds
//   all of it and not only what this phone had seen (item 268).
// - vgExportChatArchive: what goes into the archive of a whole chat (item 268): the readable VGRAM text, the same chat
//   in the WhatsApp text layout (the layout Telegram's own "import chat" reads, so the archive can be imported back
//   into a chat through the share sheet), and the photos that are already on this phone.

public struct VGChatArchiveContent {
    public let readable: String
    public let importable: String
    /// (file name inside the archive, where the photo is on this phone)
    public let photos: [(String, String)]
    public let count: Int
}

private func vgMediaLabel(_ message: Message, ru: Bool) -> [String] {
    var parts: [String] = []
    for media in message.media {
        if media is TelegramMediaImage {
            parts.append(ru ? "[фото]" : "[photo]")
        } else if let file = media as? TelegramMediaFile {
            if file.isInstantVideo {
                parts.append(ru ? "[кружок]" : "[round video]")
            } else if file.isVoice {
                parts.append(ru ? "[голосовое]" : "[voice message]")
            } else if file.isSticker || file.isAnimatedSticker {
                parts.append(ru ? "[стикер]" : "[sticker]")
            } else if file.isVideo {
                parts.append(ru ? "[видео]" : "[video]")
            } else {
                parts.append((ru ? "[файл " : "[file ") + (file.fileName ?? "") + "]")
            }
        } else if media is TelegramMediaMap {
            parts.append(ru ? "[место]" : "[location]")
        } else if media is TelegramMediaContact {
            parts.append(ru ? "[контакт]" : "[contact]")
        } else if media is TelegramMediaPoll {
            parts.append(ru ? "[опрос]" : "[poll]")
        }
    }
    return parts
}

/// The readable VGRAM text of a list of messages (oldest first). `photoName` gives the archive file name of a message's
/// photo when the photo goes into the archive; the line then says "[фото <name>]" so VGRAM can show it when opened.
private func vgReadableText(messages: [Message], title: String, accountPeerId: PeerId, onlyDeleted: Bool, ru: Bool, photoName: (Message) -> String?) -> (String, Int) {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
    formatter.dateFormat = "dd.MM.yyyy HH:mm"
    var lines: [String] = []
    lines.append((ru ? "Чат: " : "Chat: ") + title)
    lines.append((ru ? "Выгружено из VGRAM: " : "Exported from VGRAM: ") + formatter.string(from: Date()))
    lines.append("")
    var count = 0
    for message in messages {
        let isDeleted = message.attributes.contains(where: { $0 is SGDeletedMessageAttribute })
        if onlyDeleted && !isDeleted {
            continue
        }
        var author = message.author?.debugDisplayTitle ?? title
        if message.author?.id == accountPeerId {
            author = ru ? "Я" : "Me"
        }
        var parts = vgMediaLabel(message, ru: ru)
        if let name = photoName(message), let index = parts.firstIndex(of: ru ? "[фото]" : "[photo]") {
            parts[index] = (ru ? "[фото " : "[photo ") + name + "]"
        }
        if !message.text.isEmpty {
            parts.append(message.text)
        }
        if parts.isEmpty {
            continue
        }
        let mark = isDeleted ? (ru ? " (удалено)" : " (deleted)") : ""
        lines.append("[" + formatter.string(from: Date(timeIntervalSince1970: Double(message.timestamp))) + "] " + author + mark + ": " + parts.joined(separator: " "))
        count += 1
    }
    lines.insert((ru ? "Сообщений: " : "Messages: ") + "\(count)", at: 2)
    return (lines.joined(separator: "\n"), count)
}

/// item 284: the period the export covers, as Unix times (from, to), both included; nil is the whole chat.
public typealias VGExportPeriod = (from: Int32, to: Int32)

private func vgEachChatMessage(transaction: Transaction, peerId: PeerId, period: VGExportPeriod?, visit: (Message) -> Void) {
    let namespaces = peerId.namespace == Namespaces.Peer.SecretChat
        ? [Namespaces.Message.Cloud, Namespaces.Message.Local] : [Namespaces.Message.Cloud]
    for namespace in namespaces {
        transaction.withAllMessages(peerId: peerId, namespace: namespace) { message in
            if let period, message.timestamp < period.from || message.timestamp > period.to { return true }
            visit(message)
            return true
        }
    }
}

private func vgChatMessages(transaction: Transaction, peerId: PeerId, period: VGExportPeriod?, limit: Int? = nil) -> [Message] {
    var indexes: [MessageIndex] = []
    vgEachChatMessage(transaction: transaction, peerId: peerId, period: period) { indexes.append($0.index) }
    indexes.sort()
    return indexes.suffix(limit ?? indexes.count).compactMap { transaction.getMessage($0.id) }
}

public enum VGHistoryLoadError: Error { case interrupted }

public extension TelegramEngine.Messages {
    func vgExportChatText(peerId: EnginePeer.Id, onlyDeleted: Bool, ru: Bool, period: VGExportPeriod? = nil) -> Signal<String, NoError> {
        let accountPeerId = self.account.peerId
        return self.account.postbox.transaction { transaction -> String in
            let messages = vgChatMessages(transaction: transaction, peerId: peerId, period: period)
            let title = transaction.getPeer(peerId)?.debugDisplayTitle ?? ""
            return vgReadableText(messages: messages, title: title, accountPeerId: accountPeerId, onlyDeleted: onlyDeleted, ru: ru, photoName: { _ in nil }).0
        }
    }

    /// The messages of the chat (or of the period), oldest first, for the export that looks like the chat (item 286).
    /// At most the newest `limit`.
    func vgChatMessagesForPictures(peerId: EnginePeer.Id, period: VGExportPeriod?, limit: Int) -> Signal<[EngineMessage], NoError> {
        return self.account.postbox.transaction { transaction -> [EngineMessage] in
            let messages = vgChatMessages(transaction: transaction, peerId: peerId, period: period, limit: limit)
            return messages.map { EngineMessage($0) }
        }
    }

    /// The picked messages as readable text (item 268).
    func vgExportMessagesText(ids: [EngineMessage.Id], ru: Bool) -> Signal<String, NoError> {
        let accountPeerId = self.account.peerId
        return self.account.postbox.transaction { transaction -> String in
            let messages = ids.compactMap { transaction.getMessage($0) }.sorted(by: { $0.index < $1.index })
            let title = ids.first.flatMap { transaction.getPeer($0.peerId)?.debugDisplayTitle } ?? ""
            return vgReadableText(messages: messages, title: title, accountPeerId: accountPeerId, onlyDeleted: false, ru: ru, photoName: { _ in nil }).0
        }
    }

    /// A page is committed before advancing. A failed request never means end of history.
    func vgLoadFullHistory(peerId: EnginePeer.Id, stopBefore: Int32? = nil, waiting: @escaping (Int) -> Void = { _ in }) -> Signal<Int, VGHistoryLoadError> {
        let account = self.account
        return Signal { subscriber in
            let current = MetaDisposable()
            let cancelled = Atomic<Bool>(value: false)
            let queue = Queue.mainQueue()
            func step(_ upper: Int32, _ loaded: Int, _ attempt: Int) {
                guard !cancelled.with({ $0 }) else { return }
                if upper < 1 || peerId.namespace == Namespaces.Peer.SecretChat {
                    subscriber.putCompletion()
                    return
                }
                let direction: MessageHistoryViewRelativeHoleDirection = .range(start: MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: upper), end: MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: 1))
                let page: Signal<(Int32,Int)?,NoError> = fetchMessageHistoryHole(accountPeerId: account.peerId, source: .network(account.network), postbox: account.postbox, peerInput: .direct(peerId: peerId, threadId: nil), namespace: Namespaces.Message.Cloud, direction: direction, space: .everywhere, count: 100)
                |> take(1)
                |> timeout(120.0, queue: queue, alternate: .single(nil))
                |> mapToSignal { result -> Signal<(Int32, Int)?, NoError> in
                    guard let result else { return .single(nil) }
                    let ids = Set(result.ids.filter { $0.peerId == peerId && $0.namespace == Namespaces.Message.Cloud && $0.id > 0 && $0.id <= upper })
                    guard let lowest = ids.min(by: { $0.id < $1.id }) else {
                        return result.ids.isEmpty && !result.removedIndices.isEmpty ? .single((0, 0)) : .single(nil)
                    }
                    let next = lowest.id - 1
                    guard let stopBefore else { return .single((next, ids.count)) }
                    return account.postbox.transaction { transaction -> (Int32, Int)? in
                        let reached = transaction.getMessage(lowest).map { $0.timestamp < stopBefore } ?? false
                        return (reached ? 0 : next, ids.count)
                    }
                }
                |> deliverOnMainQueue
                var received = false
                queue.after(12) {
                    if !received && !cancelled.with({ $0 }) { waiting(loaded) }
                }
                func retry() {
                    if attempt >= 5 {
                        subscriber.putError(.interrupted)
                    } else {
                        waiting(loaded)
                        queue.after(Double(2 << attempt)) { step(upper, loaded, attempt + 1) }
                    }
                }
                current.set(page.startStrict(next: { value in
                    received = true
                    guard let (next, count) = value else { retry(); return }
                    let total = loaded + count
                    subscriber.putNext(total)
                    if next == 0 {
                        subscriber.putCompletion()
                    } else {
                        queue.after(1.05) { step(next, total, 0) }
                    }
                }, completed: {
                    if !received { retry() }
                }))
            }
            queue.async { step(Int32.max, 0, 0) }
            return ActionDisposable {
                _ = cancelled.swap(true)
                current.dispose()
            }
        }
    }

    /// What goes into the archive of a whole chat (item 268).
    func vgExportChatArchive(peerId: EnginePeer.Id, ru: Bool, period: VGExportPeriod? = nil) -> Signal<VGChatArchiveContent, NoError> {
        let accountPeerId = self.account.peerId
        let mediaBox = self.account.postbox.mediaBox
        return self.account.postbox.transaction { transaction -> VGChatArchiveContent in
            let title = transaction.getPeer(peerId)?.debugDisplayTitle ?? ""
            let ownName = transaction.getPeer(accountPeerId)?.debugDisplayTitle ?? (ru ? "Я" : "Me")
            let fileDate = DateFormatter()
            fileDate.locale = Locale(identifier:"en_US_POSIX")
            fileDate.dateFormat = "yyyy-MM-dd-HH-mm-ss"
            let lineDate = DateFormatter()
            lineDate.locale = Locale(identifier:"en_US_POSIX")
            lineDate.dateFormat = "dd.MM.yyyy, HH:mm:ss"
            let displayDate = DateFormatter()
            displayDate.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
            displayDate.dateFormat = "dd.MM.yyyy HH:mm"

            // Retain only the two rendered lines, never the entire peer/media
            // graph of tens of thousands of messages. Order by the full index.
            var rows: [(index:MessageIndex, readable:String, imported:String?)] = []
            var photos: [(String,String)] = []
            vgEachChatMessage(transaction:transaction, peerId:peerId, period:period) { message in
                autoreleasepool {
                    let date = Date(timeIntervalSince1970:Double(message.timestamp))
                    let own = message.author?.id == accountPeerId
                    let sender = message.author?.debugDisplayTitle ?? title
                    let author = own ? (ru ? "Я" : "Me") : sender
                    let removed = message.attributes.contains { $0 is SGDeletedMessageAttribute }
                    let mark = removed ? (ru ? " (удалено)" : " (deleted)") : ""
                    var parts = vgMediaLabel(message, ru:ru)
                    var attachment: String?
                    if photos.count < 1500,
                       let image = message.media.first(where: { $0 is TelegramMediaImage }) as? TelegramMediaImage,
                       let representation = largestImageRepresentation(image.representations),
                       let path = mediaBox.completedResourcePath(representation.resource) {
                        let name = String(format:"%08ld-PHOTO-",Int(message.id.id)) + fileDate.string(from:date) + ".jpg"
                        photos.append((name,path))
                        attachment = name
                        if let i = parts.firstIndex(of:ru ? "[фото]" : "[photo]") {
                            parts[i] = (ru ? "[фото " : "[photo ") + name + "]"
                        }
                    }
                    if !message.text.isEmpty { parts.append(message.text) }
                    let service = message.media.contains { $0 is TelegramMediaAction }
                    if parts.isEmpty {
                        parts.append(service ? (ru ? "[служебное сообщение]" : "[service message]") : (ru ? "[вложение]" : "[attachment]"))
                    }
                    let body = parts.joined(separator:" ")
                    let readable = "[" + displayDate.string(from:date) + "] " + author + mark + ": " + body
                    let prefix = "[" + lineDate.string(from:date) + "] " + (own ? ownName : sender) + ": "
                    var imported: String?
                    if !service {
                        if let attachment {
                            imported = prefix + "\u{200E}<attached: " + attachment + ">" + (message.text.isEmpty ? "" : "\n" + prefix + message.text)
                        } else {
                            imported = prefix + body
                        }
                    }
                    rows.append((message.index, readable, imported))
                }
            }
            rows.sort { $0.index < $1.index }
            var readable = (ru ? "Чат: " : "Chat: ") + title + "\n"
            readable += (ru ? "Выгружено из VGRAM: " : "Exported from VGRAM: ") + displayDate.string(from:Date()) + "\n"
            readable += (ru ? "Сообщений: " : "Messages: ") + String(rows.count) + "\n\n"
            readable += rows.lazy.map { $0.readable }.joined(separator:"\n")
            let importable = rows.lazy.compactMap { $0.imported }.joined(separator:"\n")
            return VGChatArchiveContent(readable:readable, importable:importable, photos:photos, count:rows.count)
        }
    }
}
