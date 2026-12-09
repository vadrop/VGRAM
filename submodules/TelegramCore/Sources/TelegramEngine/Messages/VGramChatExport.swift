import Foundation
import Postbox
import SwiftSignalKit

// MARK: VGRAM — chat export. Nothing here is sent anywhere: the text and files are handed to the app, which shows
// the share sheet.
// - vgExportChatText: every message kept on this phone (up to 50 000), oldest first, with the date, the author, the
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

private func vgChatMessages(transaction: Transaction, peerId: PeerId, period: VGExportPeriod? = nil) -> [Message] {
    var messages: [Message] = []
    transaction.scanTopMessages(peerId: peerId, namespace: Namespaces.Message.Cloud, limit: 50000, { message in
        messages.append(message)
        return true
    })
    if peerId.namespace == Namespaces.Peer.SecretChat {
        transaction.scanTopMessages(peerId: peerId, namespace: Namespaces.Message.Local, limit: 50000, { message in
            messages.append(message)
            return true
        })
    }
    if let period {
        messages = messages.filter { $0.timestamp >= period.from && $0.timestamp <= period.to }
    }
    messages.sort(by: { $0.index < $1.index })
    return messages
}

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
            let messages = vgChatMessages(transaction: transaction, peerId: peerId, period: period)
            return messages.suffix(limit).map { EngineMessage($0) }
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

    /// Loads the whole history of the chat from Telegram, newest to oldest, 100 messages a request, and stores it on
    /// this phone like scrolling up would. Emits how many messages came so far; completes at the start of the chat, on
    /// an error (what came stays), or after 50 000 messages. A secret chat has no history on the server.
    func vgLoadFullHistory(peerId: EnginePeer.Id, stopBefore: Int32? = nil) -> Signal<Int, NoError> {
        if peerId.namespace == Namespaces.Peer.SecretChat {
            return .complete()
        }
        let account = self.account
        func step(upper: Int32, loaded: Int, rounds: Int) -> Signal<Int, NoError> {
            if upper <= 1 || loaded >= 50000 || rounds >= 600 {
                return .complete()
            }
            let direction: MessageHistoryViewRelativeHoleDirection = .range(start: MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: upper), end: MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: 1))
            return fetchMessageHistoryHole(accountPeerId: account.peerId, source: .network(account.network), postbox: account.postbox, peerInput: .direct(peerId: peerId, threadId: nil), namespace: Namespaces.Message.Cloud, direction: direction, space: .everywhere, count: 100)
            |> take(1)
            |> mapToSignal { result -> Signal<Int, NoError> in
                guard let result else {
                    return .complete()
                }
                let ids = result.ids.filter { $0.peerId == peerId && $0.namespace == Namespaces.Message.Cloud && $0.id < upper }
                guard let lowest = ids.map({ $0.id }).min() else {
                    return .complete()
                }
                let total = loaded + ids.count
                // item 284: with a period, loading stops once the history is older than the period's start
                guard let stopBefore else {
                    return .single(total)
                    |> then(step(upper: lowest, loaded: total, rounds: rounds + 1))
                }
                return account.postbox.transaction { transaction -> Bool in
                    let oldest = transaction.getMessage(MessageId(peerId: peerId, namespace: Namespaces.Message.Cloud, id: lowest))?.timestamp
                    return oldest.map { $0 < stopBefore } ?? false
                }
                |> mapToSignal { reachedStart -> Signal<Int, NoError> in
                    if reachedStart {
                        return .single(total)
                    }
                    return .single(total)
                    |> then(step(upper: lowest, loaded: total, rounds: rounds + 1))
                }
            }
        }
        return step(upper: Int32.max, loaded: 0, rounds: 0)
    }

    /// What goes into the archive of a whole chat (item 268).
    func vgExportChatArchive(peerId: EnginePeer.Id, ru: Bool, period: VGExportPeriod? = nil) -> Signal<VGChatArchiveContent, NoError> {
        let accountPeerId = self.account.peerId
        let mediaBox = self.account.postbox.mediaBox
        return self.account.postbox.transaction { transaction -> VGChatArchiveContent in
            let messages = vgChatMessages(transaction: transaction, peerId: peerId, period: period)
            let title = transaction.getPeer(peerId)?.debugDisplayTitle ?? ""
            let ownName = transaction.getPeer(accountPeerId)?.debugDisplayTitle ?? (ru ? "Я" : "Me")

            let fileDate = DateFormatter()
            fileDate.locale = Locale(identifier: "en_US_POSIX")
            fileDate.dateFormat = "yyyy-MM-dd-HH-mm-ss"

            // Photos that are on this phone already (at most 1500), named the way the importable layout names them
            var photos: [(String, String)] = []
            var photoNames: [MessageId: String] = [:]
            for message in messages {
                if photos.count >= 1500 {
                    break
                }
                guard let image = message.media.first(where: { $0 is TelegramMediaImage }) as? TelegramMediaImage, let representation = largestImageRepresentation(image.representations), let path = mediaBox.completedResourcePath(representation.resource) else {
                    continue
                }
                let name = String(format: "%08ld-PHOTO-", Int(message.id.id)) + fileDate.string(from: Date(timeIntervalSince1970: Double(message.timestamp))) + ".jpg"
                photos.append((name, path))
                photoNames[message.id] = name
            }

            let (readable, count) = vgReadableText(messages: messages, title: title, accountPeerId: accountPeerId, onlyDeleted: false, ru: ru, photoName: { photoNames[$0.id] })

            // The WhatsApp (iPhone) layout: "[dd.MM.yyyy, HH:mm:ss] Name: text", a photo as "<attached: name>"
            let lineDate = DateFormatter()
            lineDate.locale = Locale(identifier: "en_US_POSIX")
            lineDate.dateFormat = "dd.MM.yyyy, HH:mm:ss"
            var lines: [String] = []
            for message in messages {
                if message.media.contains(where: { $0 is TelegramMediaAction }) {
                    continue
                }
                let author: String
                if message.author?.id == accountPeerId {
                    author = ownName
                } else {
                    author = message.author?.debugDisplayTitle ?? title
                }
                let prefix = "[" + lineDate.string(from: Date(timeIntervalSince1970: Double(message.timestamp))) + "] " + author + ": "
                if let name = photoNames[message.id] {
                    lines.append(prefix + "\u{200E}<attached: " + name + ">")
                    if !message.text.isEmpty {
                        lines.append(prefix + message.text)
                    }
                    continue
                }
                var parts = vgMediaLabel(message, ru: ru)
                if !message.text.isEmpty {
                    parts.append(message.text)
                }
                if parts.isEmpty {
                    continue
                }
                lines.append(prefix + parts.joined(separator: " "))
            }
            return VGChatArchiveContent(readable: readable, importable: lines.joined(separator: "\n"), photos: photos, count: count)
        }
    }
}
