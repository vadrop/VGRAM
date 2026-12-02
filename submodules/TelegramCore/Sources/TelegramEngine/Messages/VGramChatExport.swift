import Foundation
import Postbox
import SwiftSignalKit

// MARK: VGRAM — export a chat as plain text: every message kept on this phone (up to 50 000), oldest first, with
// the date, the author, the text and what media it had. Kept deleted messages are marked, and with onlyDeleted the
// file holds only them. Nothing is sent anywhere; the app hands the text to the share sheet.
public extension TelegramEngine.Messages {
    func vgExportChatText(peerId: EnginePeer.Id, onlyDeleted: Bool, ru: Bool) -> Signal<String, NoError> {
        let accountPeerId = self.account.peerId
        return self.account.postbox.transaction { transaction -> String in
            var messages: [Message] = []
            transaction.scanTopMessages(peerId: peerId, namespace: Namespaces.Message.Cloud, limit: 50000, { message in
                messages.append(message)
                return true
            })
            messages.sort(by: { $0.index < $1.index })
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
            formatter.dateFormat = "dd.MM.yyyy HH:mm"
            let chatTitle = transaction.getPeer(peerId)?.debugDisplayTitle ?? ""
            var lines: [String] = []
            lines.append((ru ? "Чат: " : "Chat: ") + chatTitle)
            lines.append((ru ? "Выгружено из VGRAM: " : "Exported from VGRAM: ") + formatter.string(from: Date()))
            lines.append("")
            var count = 0
            for message in messages {
                let isDeleted = message.attributes.contains(where: { $0 is SGDeletedMessageAttribute })
                if onlyDeleted && !isDeleted {
                    continue
                }
                var author = message.author?.debugDisplayTitle ?? ""
                if message.author?.id == accountPeerId {
                    author = ru ? "Я" : "Me"
                }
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
            return lines.joined(separator: "\n")
        }
    }
}
