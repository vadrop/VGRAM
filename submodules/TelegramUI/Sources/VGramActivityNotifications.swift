// MARK: VGram — a local notification when someone deletes or edits a message (needs "keep deleted" / "save edit
// history"). Several deletions in one chat within a few seconds (a cleared chat) become one notification.
import Foundation
import UIKit
import UserNotifications
import TelegramCore
import SGSimpleSettings
import SGStrings

final class VGActivityNotifier {
    static let shared = VGActivityNotifier()

    private var observer: NSObjectProtocol?
    private var pending: [Int64: [[String: Any]]] = [:]
    private var scheduled = Set<Int64>()

    private init() {
    }

    func start() {
        if self.observer != nil {
            return
        }
        self.observer = NotificationCenter.default.addObserver(forName: vgActivityEventNotification, object: nil, queue: .main, using: { [weak self] notification in
            guard let self, let info = notification.userInfo as? [String: Any], let peerId = info["peerId"] as? Int64 else {
                return
            }
            // MARK: VGram — "read" events come only from chats on the watch list and are shown at once
            if (info["kind"] as? String) == "read" {
                self.showRead(peerId: peerId, chat: info["chat"] as? String ?? "")
                return
            }
            let rules = AyuGramNotificationRules.current
            let kind = info["kind"] as? String
            if kind == "removedChat" {
                guard rules.chatDeletedAlerts, rules.alertsInGroups || (info["isPrivate"] as? Bool == true) else { return }
                let content = UNMutableNotificationContent()
                content.title = "VGRAM"
                content.body = (Locale.preferredLanguages.first ?? "ru").hasPrefix("ru") ? "История чата удалена" : "Chat history deleted"
                let request = UNNotificationRequest(identifier: "vg-removed-chat-\(peerId)", content: content, trigger: nil)
                UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
                return
            }
            let selected = (kind == "deleted" && rules.deletedAlerts) || (kind == "edited" && rules.editedAlerts)
            let allowed = selected && (rules.alertsInGroups || (info["isPrivate"] as? Bool == true))
            guard VadoGramSettings.notifyDeletedEdited || allowed else {
                return
            }
            self.pending[peerId, default: []].append(info)
            if !self.scheduled.contains(peerId) {
                self.scheduled.insert(peerId)
                DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: { [weak self] in
                    self?.flush(peerId: peerId)
                })
            }
        })
    }

    private func showRead(peerId: Int64, chat: String) {
        let ru = (Locale.preferredLanguages.first ?? "en").hasPrefix("ru")
        let content = UNMutableNotificationContent()
        content.title = chat.isEmpty ? "VGRAM" : chat
        content.body = ru ? "Прочитал(а) твои сообщения" : "Read your messages"
        content.threadIdentifier = "vg-read-\(peerId)"
        let request = UNNotificationRequest(identifier: "vg-read-\(peerId)", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }

    private func flush(peerId: Int64) {
        self.scheduled.remove(peerId)
        guard let events = self.pending.removeValue(forKey: peerId), let first = events.first else {
            return
        }
        let lang = Locale.preferredLanguages.first.map { String($0.prefix(2)) } ?? "en"
        let chat = first["chat"] as? String ?? ""
        let isPrivate = first["isPrivate"] as? Bool ?? false
        let content = UNMutableNotificationContent()
        content.title = chat.isEmpty ? "VGRAM" : chat
        content.threadIdentifier = "vg-activity-\(peerId)"
        content.sound = nil

        func describe(_ event: [String: Any]) -> String {
            let text = event["text"] as? String ?? ""
            if !text.isEmpty {
                return text
            }
            let media = event["media"] as? String ?? ""
            return media.isEmpty ? i18n("VGram.Notify.Message", lang) : i18n("DeletedLog.Media.\(media)", lang)
        }

        let deleted = events.filter { ($0["kind"] as? String) == "deleted" }
        let edited = events.filter { ($0["kind"] as? String) == "edited" }
        if deleted.count > 1 {
            let author = (deleted.first?["author"] as? String) ?? ""
            content.body = (isPrivate || author.isEmpty ? "" : author + ": ") + i18n("VGram.Notify.DeletedMany", lang).replacingOccurrences(of: "%@", with: "\(deleted.count)")
        } else if let event = deleted.first {
            let author = event["author"] as? String ?? ""
            content.body = (isPrivate || author.isEmpty ? "" : author + ": ") + i18n("VGram.Notify.Deleted", lang) + " " + describe(event)
        } else if let event = edited.last {
            let author = event["author"] as? String ?? ""
            let old = event["oldText"] as? String ?? ""
            content.body = (isPrivate || author.isEmpty ? "" : author + ": ") + i18n("VGram.Notify.Edited", lang) + "\n" + i18n("VGram.Notify.Was", lang) + " " + old + "\n" + i18n("VGram.Notify.Now", lang) + " " + describe(event)
        } else {
            return
        }
        if !deleted.isEmpty && !edited.isEmpty {
            content.body += "\n" + i18n("VGram.Notify.AlsoEdited", lang).replacingOccurrences(of: "%@", with: "\(edited.count)")
        }
        let rules = AyuGramNotificationRules.current
        guard rules.keywordVerdict(text: content.body, isMentionOrReply: false) != .hide else { return }
        let request = UNNotificationRequest(identifier: "vg-activity-\(peerId)-\(Int(Date().timeIntervalSince1970 * 1000))", content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
    }
}
