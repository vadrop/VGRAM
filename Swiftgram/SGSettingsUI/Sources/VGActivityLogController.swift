import SGItemListUI
import SGStrings
import SGSimpleSettings
import AccountContext
import Display
import Foundation
import ItemListUI
import LocalizedPeerData
import PresentationDataUtils
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import UIKit
import ItemListPeerItem
import PromptUI

// MARK: VGram — "Deleted and edited", opened from the button in the chat list header: chats where messages were
// deleted or edited, like the chat list, newest first, and chats where many messages vanished at once (someone
// cleared or deleted the whole chat). A chat opens as a conversation of only its deleted and edited messages.
private final class VGActivityLogArguments {
    let context: AccountContext
    let open: (EnginePeer?, EngineMessage.Id?) -> Void
    let openTrashChat: (EnginePeer, [EngineMessage.Id], String) -> Void
    let clear: () -> Void
    var openAccount: (Int) -> Void = { _ in }
    var removeChat: (EnginePeer) -> Void = { _ in }
    var chatMenu: (EnginePeer, [EngineMessage.Id]) -> Void = { _, _ in }
    var toggleCleared: () -> Void = {}
    var openSnapshots: () -> Void = {}
    var export: () -> Void = {}
    var toggleSelected: (EnginePeer.Id) -> Void = { _ in } // MARK: VGRAM — choosing several chats (item 222)

    init(context: AccountContext, open: @escaping (EnginePeer?, EngineMessage.Id?) -> Void, openTrashChat: @escaping (EnginePeer, [EngineMessage.Id], String) -> Void, clear: @escaping () -> Void) {
        self.context = context
        self.open = open
        self.openTrashChat = openTrashChat
        self.clear = clear
    }
}

private enum VGActivityLogSection: Int32 {
    case info
    case cleared
    case list
    case actions
    case accounts
}

private enum VGActivityLogEntryId: Hashable {
    case accountsHeader
    case account(Int)
    case info
    case clearedHeader
    case clearedToggle
    case cleared(Int64, Int32)
    case listHeader
    case snapshots
    case empty
    case deleted(EngineMessage.Id)
    case edited(EngineMessage.Id, Int32)
    case chat(EnginePeer.Id)
    case kindHeader(Int)
    case export
    case clear
}

private enum VGActivityLogEntry: ItemListNodeEntry {
    case info(String)
    case clearedHeader(String)
    // MARK: VGRAM — «Очищенные чаты · N»: tap to fold or unfold the list of cleared chats
    case clearedToggle(String, Int, Bool)
    case cleared(index: Int, id: VGActivityLogEntryId, chat: EnginePeer?, messageId: EngineMessage.Id?, label: String, text: String)
    case listHeader(String)
    case snapshots(String, Int)
    case empty(String)
    case row(index: Int, id: VGActivityLogEntryId, chat: EnginePeer?, messageId: EngineMessage.Id?, label: String, text: String)
    case chat(index: Int, peer: EnginePeer, messageIds: [EngineMessage.Id], text: String, label: String, selecting: Bool, selected: Bool)
    // MARK: VGRAM — item 310: the chats in sections — personal, groups, channels, secret chats
    case kindHeader(index: Int, kind: Int, text: String)
    // MARK: VGRAM — save the whole journal as a text file (share sheet)
    case export(String)
    case clear(String)
    // MARK: VGRAM — the journal of every account in one place: your other accounts with how much was deleted there
    case accountsHeader(String)
    case account(index: Int, peer: EnginePeer, count: Int)

    var section: ItemListSectionId {
        switch self {
        case .info:
            return VGActivityLogSection.info.rawValue
        case .clearedHeader, .clearedToggle, .cleared:
            return VGActivityLogSection.cleared.rawValue
        case .listHeader, .snapshots, .empty, .row, .chat, .kindHeader:
            return VGActivityLogSection.list.rawValue
        case .export, .clear:
            return VGActivityLogSection.actions.rawValue
        case .accountsHeader, .account:
            return VGActivityLogSection.accounts.rawValue
        }
    }

    var stableId: VGActivityLogEntryId {
        switch self {
        case .info:
            return .info
        case .clearedHeader:
            return .clearedHeader
        case .clearedToggle:
            return .clearedToggle
        case let .cleared(_, id, _, _, _, _):
            return id
        case .snapshots:
            return .snapshots
        case .listHeader:
            return .listHeader
        case .empty:
            return .empty
        case let .row(_, id, _, _, _, _):
            return id
        case let .chat(_, peer, _, _, _, _, _):
            return .chat(peer.id)
        case let .kindHeader(_, kind, _):
            return .kindHeader(kind)
        case .export:
            return .export
        case .clear:
            return .clear
        case .accountsHeader:
            return .accountsHeader
        case let .account(index, _, _):
            return .account(index)
        }
    }

    private var sortIndex: Int {
        switch self {
        case .info:
            return 0
        case .clearedHeader:
            return 1
        case .clearedToggle:
            return 2
        case let .cleared(index, _, _, _, _, _):
            return 3 + index
        case .listHeader:
            return 100000
        case .snapshots, .empty:
            return 100001
        case let .row(index, _, _, _, _, _):
            return 100002 + index
        case let .chat(index, _, _, _, _, _, _):
            return 100002 + index
        case let .kindHeader(index, _, _):
            return 100002 + index
        case .export:
            return Int.max - 1
        case .clear:
            return Int.max
        case .accountsHeader:
            return 50000
        case let .account(index, _, _):
            return 50001 + index
        }
    }

    static func <(lhs: VGActivityLogEntry, rhs: VGActivityLogEntry) -> Bool {
        return lhs.sortIndex < rhs.sortIndex
    }

    static func ==(lhs: VGActivityLogEntry, rhs: VGActivityLogEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.info(l), .info(r)), let (.clearedHeader(l), .clearedHeader(r)), let (.listHeader(l), .listHeader(r)), let (.empty(l), .empty(r)), let (.clear(l), .clear(r)), let (.export(l), .export(r)):
            return l == r
        case let (.cleared(li, lid, lc, lm, ll, lt), .cleared(ri, rid, rc, rm, rl, rt)):
            return li == ri && lid == rid && lc == rc && lm == rm && ll == rl && lt == rt
        case let (.row(li, lid, lc, lm, ll, lt), .row(ri, rid, rc, rm, rl, rt)):
            return li == ri && lid == rid && lc == rc && lm == rm && ll == rl && lt == rt
        case let (.chat(li, lp, lm, lt, ll, ls, lsel), .chat(ri, rp, rm, rt, rl, rs, rsel)):
            if ls != rs || lsel != rsel {
                return false
            }
            return li == ri && lp == rp && lm == rm && lt == rt && ll == rl
        case let (.kindHeader(li, lk, lt), .kindHeader(ri, rk, rt)):
            return li == ri && lk == rk && lt == rt
        case let (.snapshots(lt, lc), .snapshots(rt, rc)):
            return lt == rt && lc == rc
        case let (.clearedToggle(lt, lc, le), .clearedToggle(rt, rc, re)):
            return lt == rt && lc == rc && le == re
        case let (.accountsHeader(l), .accountsHeader(r)):
            return l == r
        case let (.account(li, lp, lc), .account(ri, rp, rc)):
            return li == ri && lp == rp && lc == rc
        default:
            return false
        }
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGActivityLogArguments
        switch self {
        case let .empty(text):
            let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
            return VGControlItem(data:presentationData,sectionId:self.section,title:ru ? "Журнал" : "Journal",subtitle:text,symbol:"tray",showIcon:true,journal:true)
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .clearedHeader(text), let .listHeader(text), let .accountsHeader(text), let .kindHeader(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .account(index, peer, count):
            return ItemListPeerItem(presentationData: presentationData, dateTimeFormat: PresentationDateTimeFormat(), nameDisplayOrder: .firstLast, context: arguments.context, peer: peer, presence: nil, text: .text(presentationData.strings.baseLanguageCode.hasPrefix("ru") ? "Журнал аккаунта" : "Account journal", .secondary), label: .badge("\(count)"), editing: ItemListPeerItemEditing(editable: false, editing: false, revealed: nil), switchValue: nil, enabled: true, selectable: true, sectionId: self.section, action: {
                arguments.openAccount(index)
            }, setPeerIdWithRevealedOptions: { _, _ in }, removePeer: { _ in })
        case let .snapshots(title, count):
            return VGControlItem(data:presentationData,sectionId:self.section,title:title+"  ·  "+String(count),symbol:"archivebox",showIcon:true,open:{
                arguments.openSnapshots()
            })
        case let .clearedToggle(title, count, expanded):
            // MARK: VGRAM — the red badge counts only wiped chats not looked at yet (item 153); opening the list reads them
            return VGControlItem(data:presentationData,sectionId:self.section,title:title+(count > 0 ? "  ·  "+String(count) : ""),symbol:expanded ? "folder.fill" : "folder",selectedValue:expanded,showIcon:true,open:{
                arguments.toggleCleared()
            })
        case let .cleared(_, _, chat, messageId, label, text) where chat != nil:
            // A short row: avatar, name, «очищен · 274 сообщ.» and the date
            return ItemListPeerItem(presentationData: presentationData, dateTimeFormat: PresentationDateTimeFormat(), nameDisplayOrder: .firstLast, context: arguments.context, peer: chat!, presence: nil, text: .text(text, .secondary), label: .text(label, .standard, nil, false), editing: ItemListPeerItemEditing(editable: false, editing: false, revealed: nil), switchValue: nil, enabled: true, selectable: true, sectionId: self.section, action: {
                arguments.open(chat, messageId)
            }, setPeerIdWithRevealedOptions: { _, _ in }, removePeer: { _ in })
        case let .cleared(_, _, chat, messageId, label, text), let .row(_, _, chat, messageId, label, text):
            return VGControlItem(data:presentationData,sectionId:self.section,title:label,subtitle:text,symbol:"text.magnifyingglass",showIcon:true,journal:true,open:{
                arguments.open(chat, messageId)
            })
        case let .chat(_, peer, messageIds, text, label, selecting, selected):
            return ItemListPeerItem(presentationData: presentationData, dateTimeFormat: PresentationDateTimeFormat(), nameDisplayOrder: .firstLast, context: arguments.context, peer: peer, presence: nil, text: .text(text, .secondary), label: (label.isEmpty || selecting) ? .none : .badge(label), // MARK: VGRAM — new since last opened, like unread messages
 editing: ItemListPeerItemEditing(editable: !selecting, editing: false, revealed: nil), switchValue: selecting ? ItemListPeerItemSwitch(value: selected, style: .leftCheck) : nil, enabled: true, selectable: true, sectionId: self.section, action: {
                // MARK: VGRAM — while choosing, a tap ticks the chat (item 222)
                if selecting {
                    arguments.toggleSelected(peer.id)
                    return
                }
                vgMarkJournalChatSeen(accountPeerId: arguments.context.account.peerId.toInt64(), peerId: peer.id.toInt64())
                arguments.openTrashChat(peer, messageIds, peer.debugDisplayTitle)
            }, setPeerIdWithRevealedOptions: { _, _ in }, removePeer: { _ in
                // MARK: VGram — swipe left on a chat to clear its journal
                arguments.removeChat(peer)
            }, contextAction: { _, _ in
                // MARK: VGRAM — press and hold a chat: open it or delete just this chat from the journal
                arguments.chatMenu(peer, messageIds)
            })
        case let .export(text):
            return VGControlItem(data:presentationData,sectionId:self.section,title:text,symbol:"square.and.arrow.up",showIcon:true,open:{
                arguments.export()
            })
        case let .clear(text):
            return VGControlItem(data:presentationData,sectionId:self.section,title:text,symbol:"trash",showIcon:true,destructive:true,open:{
                arguments.clear()
            })
        }
    }
}

// MARK: VGRAM — what was already looked at in each chat's journal, per account: the badge counts only what was
// deleted or changed after that, like unread messages, and goes down once the chat's journal is opened.
private func vgJournalSeenKey(_ accountPeerId: Int64) -> String {
    return "vadogram.journalSeen.\(accountPeerId)"
}

private func vgJournalSeen(accountPeerId: Int64) -> [String: Int32] {
    let raw = UserDefaults.standard.dictionary(forKey: vgJournalSeenKey(accountPeerId)) ?? [:]
    var result: [String: Int32] = [:]
    for (key, value) in raw {
        if let number = value as? NSNumber {
            result[key] = number.int32Value
        }
    }
    return result
}

private let vgJournalSeenChanged = Notification.Name("vadogram.journalSeenChanged")

private func vgMarkJournalChatSeen(accountPeerId: Int64, peerId: Int64) {
    vgMarkJournalChatSeen(accountPeerId: accountPeerId, peerIdKey: "\(peerId)")
}

private func vgMarkJournalChatSeen(accountPeerId: Int64, peerIdKey: String) {
    var raw = UserDefaults.standard.dictionary(forKey: vgJournalSeenKey(accountPeerId)) ?? [:]
    raw[peerIdKey] = NSNumber(value: Int32(Date().timeIntervalSince1970))
    UserDefaults.standard.set(raw, forKey: vgJournalSeenKey(accountPeerId))
    NotificationCenter.default.post(name: vgJournalSeenChanged, object: nil)
}

private func vgJournalSeenSignal(accountPeerId: Int64) -> Signal<[String: Int32], NoError> {
    return Signal { subscriber in
        subscriber.putNext(vgJournalSeen(accountPeerId: accountPeerId))
        let observer = NotificationCenter.default.addObserver(forName: vgJournalSeenChanged, object: nil, queue: .main, using: { _ in
            subscriber.putNext(vgJournalSeen(accountPeerId: accountPeerId))
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

private func vgActivityLogEntries(presentationData: PresentationData, deleted: [SGDeletedMessageLogItem], edited: [VGEditLogItem], clearedExpanded: Bool, seen: [String: Int32] = [:], selecting: Bool = false, selected: Set<EnginePeer.Id> = Set()) -> [VGActivityLogEntry] {
    let strings = presentationData.strings
    let lang = strings.baseLanguageCode
    let ru = lang.hasPrefix("ru")

    let dateFormatter = DateFormatter()
    dateFormatter.dateStyle = .short
    dateFormatter.timeStyle = .short

    func chatTitle(_ chat: EnginePeer?) -> String {
        return chat?.displayTitle(strings: strings, displayOrder: presentationData.nameDisplayOrder) ?? i18n("DeletedLog.UnknownChat", lang)
    }
    func label(_ kind: String, chat: EnginePeer?, author: EnginePeer?, date: Int32) -> String {
        var result = kind + " · " + chatTitle(chat)
        if let author, author.id != chat?.id {
            result += " · " + author.displayTitle(strings: strings, displayOrder: presentationData.nameDisplayOrder)
        }
        result += " · " + dateFormatter.string(from: Date(timeIntervalSince1970: Double(date)))
        return result
    }
    func short(_ text: String) -> String {
        return text.count > 400 ? String(text.prefix(400)) + "…" : text
    }

    var entries: [VGActivityLogEntry] = []
    var bytes = 0
    for item in deleted {
        bytes += item.entry.text.utf8.count + 64
    }
    for item in edited {
        bytes += item.entry.oldText.utf8.count + item.entry.newText.utf8.count + 64
    }
    let sizeText = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    let countText = ru ? "В журнале \(deleted.count) удалённых и \(edited.count) изменённых, около \(sizeText)." : "The journal holds \(deleted.count) deleted and \(edited.count) edited, about \(sizeText)."
    // MARK: VGRAM — no grey paragraph on top any more (item 221): only the count, in the section's name below
    _ = countText

    // Many messages of one chat deleted within a few seconds: the chat was cleared or deleted.
    var groups: [(chat: EnginePeer?, peerId: Int64, latest: SGDeletedMessageLogItem, count: Int, date: Int32)] = []
    for item in deleted where !item.entry.mediaKind.hasPrefix("expired_") {
        let peerId = item.entry.messageId.peerId.toInt64()
        if let index = groups.firstIndex(where: { $0.peerId == peerId && abs($0.date - item.entry.deletedDate) <= 5 }) {
            groups[index].count += 1
        } else {
            groups.append((chat: item.chat, peerId: peerId, latest: item, count: 1, date: item.entry.deletedDate))
        }
    }
    let cleared = groups.filter { $0.count >= 5 }
    if !cleared.isEmpty {
        let wipedSeen = seen["wiped"] ?? 0
        let unseenWiped = cleared.filter { $0.date > wipedSeen }.count
        entries.append(.clearedToggle(ru ? "Очищенные чаты" : "Cleared chats", unseenWiped, clearedExpanded))
        if clearedExpanded {
            let shortDate = DateFormatter()
            shortDate.dateFormat = "dd.MM HH:mm"
            for (index, group) in cleared.prefix(50).enumerated() {
                let date = shortDate.string(from: Date(timeIntervalSince1970: Double(group.date)))
                if group.chat != nil {
                    let text = ru ? "очищен · \(group.count) сообщ." : "cleared · \(group.count) msgs"
                    entries.append(.cleared(index: index, id: .cleared(group.peerId, group.date), chat: group.chat, messageId: group.latest.entry.messageId, label: date, text: text))
                } else {
                    let text = ru ? "Чат очищен · \(group.count) сообщ." : "Chat cleared · \(group.count) msgs"
                    entries.append(.cleared(index: index, id: .cleared(group.peerId, group.date), chat: nil, messageId: group.latest.entry.messageId, label: chatTitle(group.chat) + " · " + date, text: text))
                }
            }
        }
    }

    // MARK: VGram — one row per chat, like the chat list; a tap opens that chat's deleted and edited messages as a
    // conversation
    let selectedCount = selected.count
    entries.append(.listHeader(selecting ? (ru ? "Выбрано: \(selectedCount)" : "Selected: \(selectedCount)") : (ru ? "Удалено \(deleted.count)   ·   Изменено \(edited.count)   ·   \(sizeText)" : "Deleted \(deleted.count)   ·   Edited \(edited.count)   ·   \(sizeText)")))
    struct ChatGroup {
        var peer: EnginePeer?
        var ids: [EngineMessage.Id] = []
        var deleted = 0
        var edited = 0
        var expired = 0
        var lastDate: Int32 = 0
        var lastText = ""
        var unseen = 0
    }
    var chatGroups: [Int64: ChatGroup] = [:]
    func note(_ peer: EnginePeer?, peerId: Int64, id: EngineMessage.Id, date: Int32, text: String, isEdit: Bool, isExpired: Bool = false) {
        var group = chatGroups[peerId] ?? ChatGroup()
        if group.peer == nil {
            group.peer = peer
        }
        if !group.ids.contains(id) {
            group.ids.append(id)
        }
        if date > (seen["\(peerId)"] ?? 0) {
            group.unseen += 1
        }
        if isEdit {
            group.edited += 1
        } else if isExpired {
            group.expired += 1
        } else {
            group.deleted += 1
        }
        if date >= group.lastDate {
            group.lastDate = date
            group.lastText = text
        }
        chatGroups[peerId] = group
    }
    for item in deleted where item.isKept {
        var text = item.entry.text
        // MARK: VGram — an expired timed or view-once photo or video: "Истекло: Фото"
        let isExpired = item.entry.mediaKind.hasPrefix("expired_")
        let mediaKind = isExpired ? String(item.entry.mediaKind.dropFirst("expired_".count)) : item.entry.mediaKind
        if !mediaKind.isEmpty {
            let mediaLabel = i18n("DeletedLog.Media.\(mediaKind)", lang)
            text = text.isEmpty ? mediaLabel : mediaLabel + ": " + text
        }
        let prefix = isExpired ? (ru ? "Истекло: " : "Expired: ") : (ru ? "Удалено: " : "Deleted: ")
        note(item.chat, peerId: item.entry.messageId.peerId.toInt64(), id: item.entry.messageId, date: item.entry.deletedDate, text: prefix + text, isEdit: false, isExpired: isExpired)
    }
    for item in edited {
        note(item.chat, peerId: item.entry.messageId.peerId.toInt64(), id: item.entry.messageId, date: item.entry.date, text: (ru ? "Изменено: " : "Edited: ") + item.entry.newText, isEdit: true)
    }
    // MARK: VGRAM — item 310: personal chats, groups, channels and secret chats each under their own heading
    func kind(_ peer: EnginePeer?) -> Int {
        switch peer {
        case .secretChat:
            return 3
        case .legacyGroup:
            return 1
        case let .channel(channel):
            // MARK: VGRAM — item 310: chats that belong to a community get a heading of their own
            if channel.linkedCommunityId != nil {
                return 4
            }
            if case .broadcast = channel.info {
                return 2
            }
            return 1
        case .community:
            return 4
        default:
            return 0
        }
    }
    let sortedGroups = chatGroups.values.filter { $0.peer != nil }.sorted(by: { lhs, rhs in
        let lk = kind(lhs.peer), rk = kind(rhs.peer)
        if lk != rk {
            return lk < rk
        }
        return lhs.lastDate > rhs.lastDate
    })
    // A snapshot remains part of this account's journal even when the live
    // message or peer has gone. Do not pass missing ids to the chat renderer.
    let archived = deleted.reduce(0) { $0 + ((!$1.isKept || $1.chat == nil) ? 1 : 0) }
    if archived > 0 && !selecting {
        entries.append(.snapshots(ru ? "Архив без оригиналов" : "Archived copies", archived))
    }
    if sortedGroups.isEmpty {
        if archived == 0 {
            entries.append(.empty(i18n("DeletedLog.Empty", lang)))
        } else if !selecting {
            entries.append(.export(ru ? "Сохранить журнал в файл" : "Save journal to file"))
            entries.append(.clear(i18n("DeletedLog.Clear", lang)))
        }
    } else {
        let timeFormatter = DateFormatter()
        timeFormatter.dateStyle = .short
        timeFormatter.timeStyle = .short
        let kindTitles = ru ? ["Личные", "Группы", "Каналы", "Секретные чаты", "Сообщества"] : ["Personal", "Groups", "Channels", "Secret chats", "Communities"]
        var lastKind = -1
        var running = 0
        for group in sortedGroups.prefix(500) {
            guard let peer = group.peer else {
                continue
            }
            let peerKind = kind(peer)
            if peerKind != lastKind {
                lastKind = peerKind
                entries.append(.kindHeader(index: running, kind: peerKind, text: kindTitles[peerKind]))
                running += 1
            }
            let index = running
            running += 1
            var counts: [String] = []
            if group.deleted > 0 {
                counts.append((ru ? "удалено " : "deleted ") + "\(group.deleted)")
            }
            if group.edited > 0 {
                counts.append((ru ? "изменено " : "edited ") + "\(group.edited)")
            }
            if group.expired > 0 {
                counts.append((ru ? "истекло " : "expired ") + "\(group.expired)")
            }
            let preview = short(group.lastText.replacingOccurrences(of: "\n", with: " "))
            // MARK: VGRAM — the badge shows how many messages were deleted in this chat (or changed, if none were deleted)
            let text = timeFormatter.string(from: Date(timeIntervalSince1970: Double(group.lastDate))) + " · " + counts.joined(separator: ", ") + " · " + preview
            entries.append(.chat(index: index, peer: peer, messageIds: group.ids, text: text, label: group.unseen > 0 ? "\(group.unseen)" : "", selecting: selecting, selected: selected.contains(peer.id)))
        }
        if selecting {
            entries.append(.export(ru ? "Сохранить выбранные в файл" : "Save the chosen to a file"))
            entries.append(.clear(ru ? "Удалить выбранные из журнала" : "Delete the chosen from the journal"))
        } else {
            entries.append(.export(ru ? "Сохранить журнал в файл" : "Save the journal to a file"))
            entries.append(.clear(i18n("DeletedLog.Clear", lang)))
        }
    }
    return entries
}

public func vgActivityLogController(context: AccountContext) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    // MARK: VGRAM — choosing several chats to delete or save (item 222)
    let selectionPromise = Promise<(Bool, Set<EnginePeer.Id>)>((false, Set()))
    var selecting = false
    var selected = Set<EnginePeer.Id>()
    let updateSelection: () -> Void = {
        selectionPromise.set(.single((selecting, selected)))
    }
    var navigationControllerImpl: (() -> NavigationController?)?

    vgMarkActivitySeen()

    var latestDeleted: [SGDeletedMessageLogItem] = []
    let arguments = VGActivityLogArguments(context: context, open: { chat, messageId in
        if let id = messageId, latestDeleted.contains(where: { $0.entry.messageId == id && (!$0.isKept || $0.chat == nil) }) {
            navigationControllerImpl?()?.pushViewController(sgDeletedMessagesLogController(context:context,snapshotsOnly:true,focusedId:id))
            return
        }
        guard let chat, let navigationController = navigationControllerImpl?() else {
            return
        }
        var subject: ChatControllerSubject?
        if let messageId {
            subject = .message(id: .id(messageId), highlight: ChatControllerSubject.MessageHighlight(quote: nil), timecode: nil, setupReply: false)
        }
        context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(chat), subject: subject, keepStack: .always))
    }, openTrashChat: { peer, messageIds, title in
        guard let navigationController = navigationControllerImpl?() else {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        let contents = VGTrashChatContents(context: context, title: peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder), subtitle: ru ? "удалённые и изменённые" : "deleted and edited", messageIds: messageIds)
        let chatController = context.sharedContext.makeChatController(context: context, chatLocation: .customChatContents, subject: .customChatContents(contents: contents), botStart: nil, mode: .standard(.default), params: nil)
        navigationController.pushViewController(chatController)
    }, clear: {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let lang = presentationData.strings.baseLanguageCode
        if selecting {
            let ru = lang.hasPrefix("ru")
            let chosen = selected
            guard !chosen.isEmpty else {
                return
            }
            presentControllerImpl?(textAlertController(context: context, title: nil, text: ru ? "Удалить из журнала выбранные чаты (\(chosen.count))? Сами сохранённые сообщения останутся в чатах." : "Delete the chosen chats (\(chosen.count)) from the journal? The kept messages stay in the chats.", actions: [
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .destructiveAction, title: ru ? "Удалить" : "Delete", action: {
                    for peerId in chosen {
                        let _ = vgRemoveFromActivityLog(account: context.account, peerId: peerId, messageIds: []).start()
                    }
                    selecting = false
                    selected = Set()
                    updateSelection()
                })
            ]))
            return
        }
        presentControllerImpl?(textAlertController(context: context, title: nil, text: i18n("DeletedLog.Clear.Confirm", lang), actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: i18n("DeletedLog.Clear", lang), action: {
                let _ = sgClearDeletedMessagesLog(account: context.account).start()
                vgClearEditLog()
            })
        ]))
    })

    arguments.toggleSelected = { peerId in
        if selected.contains(peerId) {
            selected.remove(peerId)
        } else {
            selected.insert(peerId)
        }
        updateSelection()
    }

    arguments.removeChat = { peer in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        let title = peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
        presentControllerImpl?(textAlertController(context: context, title: nil, text: ru ? "Очистить журнал чата «\(title)»? Сами сохранённые сообщения останутся в чате." : "Clear the journal of «\(title)»? The kept messages stay in the chat.", actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: ru ? "Очистить" : "Clear", action: {
                let _ = vgRemoveFromActivityLog(account: context.account, peerId: peer.id, messageIds: []).start()
            })
        ]))
    }

    arguments.chatMenu = { [weak arguments] peer, messageIds in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        let title = peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
        presentControllerImpl?(textAlertController(context: context, title: title, text: ru ? "\(messageIds.count) сообщ. в журнале" : "\(messageIds.count) messages in the journal", actions: [
            TextAlertAction(type: .genericAction, title: ru ? "Открыть" : "Open", action: {
                vgMarkJournalChatSeen(accountPeerId: context.account.peerId.toInt64(), peerId: peer.id.toInt64())
                arguments?.openTrashChat(peer, messageIds, peer.debugDisplayTitle)
            }),
            TextAlertAction(type: .destructiveAction, title: ru ? "Удалить чат из журнала" : "Delete chat from journal", action: {
                arguments?.removeChat(peer)
            }),
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {})
        ], actionLayout: .vertical))
    }

    // MARK: VGRAM — the other logged-in accounts, each with its journal size; a tap opens that account's journal
    var otherContexts: [AccountContext] = []
    arguments.openSnapshots = {
        navigationControllerImpl?()?.pushViewController(sgDeletedMessagesLogController(context: context, snapshotsOnly: true))
    }
    arguments.openAccount = { index in
        guard index < otherContexts.count, let navigationController = navigationControllerImpl?() else {
            return
        }
        navigationController.pushViewController(vgActivityLogController(context: otherContexts[index]))
    }
    // MARK: VGRAM — the wiped chats start folded
    let clearedExpandedPromise = ValuePromise<Bool>(false, ignoreRepeated: true)
    var clearedExpandedValue = false
    arguments.toggleCleared = {
        clearedExpandedValue = !clearedExpandedValue
        clearedExpandedPromise.set(clearedExpandedValue)
        if clearedExpandedValue {
            vgMarkJournalChatSeen(accountPeerId: context.account.peerId.toInt64(), peerIdKey: "wiped")
        }
    }

    // MARK: VGRAM — "Save the journal to a file": every deleted and edited message as plain text, newest first
    var latestEdited: [VGEditLogItem] = []
    var exportHost: (() -> UIViewController?)?
    arguments.export = {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .medium
        func title(_ chat: EnginePeer?) -> String {
            return chat?.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) ?? "?"
        }
        var lines: [(Int32, String)] = []
        let onlyChosen = selecting
        let chosen = selected
        for item in latestDeleted where !onlyChosen || chosen.contains(item.entry.messageId.peerId) {
            var line = formatter.string(from: Date(timeIntervalSince1970: Double(item.entry.deletedDate))) + " · " + (ru ? "УДАЛЕНО" : "DELETED") + " · " + title(item.chat)
            if let author = item.author, author.id != item.chat?.id {
                line += " · " + title(author)
            }
            line += "\n" + (item.entry.text.isEmpty ? "[" + item.entry.mediaKind + "]" : item.entry.text)
            lines.append((item.entry.deletedDate, line))
        }
        for item in latestEdited where !onlyChosen || chosen.contains(item.entry.messageId.peerId) {
            var line = formatter.string(from: Date(timeIntervalSince1970: Double(item.entry.date))) + " · " + (ru ? "ИЗМЕНЕНО" : "EDITED") + " · " + title(item.chat)
            line += "\n" + (ru ? "Было: " : "Was: ") + item.entry.oldText + "\n" + (ru ? "Стало: " : "Now: ") + item.entry.newText
            lines.append((item.entry.date, line))
        }
        lines.sort(by: { $0.0 > $1.0 })
        let text = (ru ? "VGRAM · удалённые и изменённые\n\n" : "VGRAM · deleted and edited\n\n") + lines.map { $0.1 }.joined(separator: "\n\n")
        let dayFormatter = DateFormatter()
        dayFormatter.dateFormat = "yyyy-MM-dd"
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("VGRAM-journal-\(dayFormatter.string(from: Date())).txt")
        guard (try? text.data(using: .utf8)?.write(to: url, options: .atomic)) != nil, let host = exportHost?() else {
            return
        }
        let activity = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        activity.popoverPresentationController?.sourceView = host.view
        activity.popoverPresentationController?.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.midY, width: 1.0, height: 1.0)
        host.present(activity, animated: true)
    }

    // MARK: VGRAM — the journal belongs to the account that is open now; switching accounts shows that account's journal
    // (the user asked not to see the other accounts here)
    let signal = combineLatest(queue: Queue.mainQueue(), context.sharedContext.presentationData, sgDeletedMessagesLog(account: context.account), vgEditLog(account: context.account), clearedExpandedPromise.get(), vgJournalSeenSignal(accountPeerId: context.account.peerId.toInt64()), selectionPromise.get())
    |> map { presentationData, deleted, edited, clearedExpanded, seen, selection -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let presentationData = vadoGramMonochrome(presentationData)
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        otherContexts = []
        latestDeleted = deleted
        latestEdited = edited
        let entries = vgActivityLogEntries(presentationData: presentationData, deleted: deleted, edited: edited, clearedExpanded: clearedExpanded, seen: seen, selecting: selection.0, selected: selection.1)
        // MARK: VGRAM — search the journal by text
        let searchButton = ItemListNavigationButton(content: .icon(.search), style: .regular, enabled: true, action: {
            presentControllerImpl?(promptController(context: context, text: ru ? "Что искать в удалённых и изменённых" : "Search deleted and edited", value: nil, characterLimit: 100, apply: { value in
                guard let query = value?.trimmingCharacters(in: .whitespacesAndNewlines), !query.isEmpty else {
                    return
                }
                navigationControllerImpl?()?.pushViewController(vgActivitySearchController(context: context, query: query, deleted: deleted, edited: edited))
            }))
        })
        // MARK: VGRAM — «Выбрать» on the right like iOS (item 222); the search stays next to it while not choosing
        let selectButton = ItemListNavigationButton(content: .text(selection.0 ? presentationData.strings.Common_Done : (ru ? "Выбрать" : "Select")), style: selection.0 ? .bold : .regular, enabled: true, action: {
            selecting = !selecting
            selected = Set()
            updateSelection()
        })
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(ru ? "Журнал" : "Journal"), leftNavigationButton: nil, rightNavigationButton: selectButton, secondaryRightNavigationButton: selection.0 ? nil : searchButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    // MARK: VGRAM — while choosing: put a finger on a tick and draw it down (or up), every chat it passes is ticked
    // (or unticked, when the first one was ticked), like choosing photos in Photos
    let swipeSelect = VGSwipeSelect()
    swipeSelect.isActive = { selecting }
    swipeSelect.listView = { [weak controller] in controller?.vgListView }
    swipeSelect.isSelected = { selected.contains($0) }
    swipeSelect.setSelected = { peerId, value in
        if value {
            selected.insert(peerId)
        } else {
            selected.remove(peerId)
        }
        updateSelection()
    }
    controller.didAppear = { [weak controller] _ in
        guard let controller, swipeSelect.recognizer == nil else {
            return
        }
        swipeSelect.attach(to: controller.view)
    }
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root), with: nil)
    }
    navigationControllerImpl = { [weak controller] in
        return controller?.navigationController as? NavigationController
    }
    exportHost = { [weak controller] in
        return controller?.view.window?.rootViewController
    }
    return controller
}


// MARK: VGRAM — journal search results: every deleted or edited message whose text holds the query
private func vgActivitySearchController(context: AccountContext, query: String, deleted: [SGDeletedMessageLogItem], edited: [VGEditLogItem]) -> ViewController {
    var navigationControllerImpl: (() -> NavigationController?)?
    let arguments = VGActivityLogArguments(context: context, open: { chat, messageId in
        if let id = messageId, deleted.contains(where: { $0.entry.messageId == id && (!$0.isKept || $0.chat == nil) }) {
            navigationControllerImpl?()?.pushViewController(sgDeletedMessagesLogController(context: context, snapshotsOnly: true, focusedId: id))
            return
        }
        guard let chat, let navigationController = navigationControllerImpl?() else {
            return
        }
        var subject: ChatControllerSubject?
        if let messageId {
            subject = .message(id: .id(messageId), highlight: ChatControllerSubject.MessageHighlight(quote: nil), timecode: nil, setupReply: false)
        }
        context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(chat), subject: subject, keepStack: .always))
    }, openTrashChat: { _, _, _ in }, clear: {})
    let folded = query.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    func matches(_ text: String) -> Bool {
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).contains(folded)
    }
    let signal = context.sharedContext.presentationData
    |> map { presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        let formatter = DateFormatter()
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        func title(_ chat: EnginePeer?) -> String {
            return chat?.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) ?? ""
        }
        var rows: [(Int32, VGActivityLogEntry)] = []
        for item in deleted where matches(item.entry.text) {
            let label = (ru ? "Удалено · " : "Deleted · ") + title(item.chat) + " · " + formatter.string(from: Date(timeIntervalSince1970: Double(item.entry.deletedDate)))
            rows.append((item.entry.deletedDate, .row(index: 0, id: .deleted(item.entry.messageId), chat: item.chat, messageId: item.entry.messageId, label: label, text: item.entry.text)))
        }
        for item in edited where matches(item.entry.oldText) || matches(item.entry.newText) {
            let label = (ru ? "Изменено · " : "Edited · ") + title(item.chat) + " · " + formatter.string(from: Date(timeIntervalSince1970: Double(item.entry.date)))
            rows.append((item.entry.date, .row(index: 0, id: .edited(item.entry.messageId, item.entry.date), chat: item.chat, messageId: item.entry.messageId, label: label, text: item.entry.oldText + " → " + item.entry.newText)))
        }
        rows.sort(by: { $0.0 > $1.0 })
        var entries: [VGActivityLogEntry] = [.listHeader((ru ? "НАЙДЕНО: " : "FOUND: ") + "\(rows.count)")]
        for (index, row) in rows.prefix(500).enumerated() {
            if case let .row(_, id, chat, messageId, label, text) = row.1 {
                entries.append(.row(index: index, id: id, chat: chat, messageId: messageId, label: label, text: text))
            }
        }
        if rows.isEmpty {
            entries.append(.empty(ru ? "Ничего не нашлось." : "Nothing found."))
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(query), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks)
        return (controllerState, (listState, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    navigationControllerImpl = { [weak controller] in
        return controller?.navigationController as? NavigationController
    }
    return controller
}

// MARK: VGRAM — ticking chats by drawing a finger over their ticks
final class VGSwipeSelect: NSObject, UIGestureRecognizerDelegate {
    var isActive: () -> Bool = { false }
    var listView: () -> ListView? = { nil }
    var isSelected: (EnginePeer.Id) -> Bool = { _ in false }
    var setSelected: (EnginePeer.Id, Bool) -> Void = { _, _ in }
    private(set) var recognizer: UIPanGestureRecognizer?
    private var mode: Bool?
    private var touched = Set<EnginePeer.Id>()

    func attach(to view: UIView) {
        let recognizer = UIPanGestureRecognizer(target: self, action: #selector(self.pan(_:)))
        recognizer.delegate = self
        recognizer.maximumNumberOfTouches = 1
        view.addGestureRecognizer(recognizer)
        self.recognizer = recognizer
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard self.isActive(), let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else {
            return false
        }
        // Only from the ticks on the left, and more down than sideways, so scrolling elsewhere still scrolls
        let location = pan.location(in: view)
        let velocity = pan.velocity(in: view)
        return location.x < 80.0 && abs(velocity.y) >= abs(velocity.x)
    }

    private func peerId(at point: CGPoint, in view: UIView) -> EnginePeer.Id? {
        guard let listView = self.listView() else {
            return nil
        }
        var result: EnginePeer.Id?
        listView.forEachVisibleItemNode { node in
            guard result == nil, let peerNode = node as? ItemListPeerItemNode, let peerId = peerNode.vgPeerId else {
                return
            }
            let frame = peerNode.view.convert(peerNode.view.bounds, to: view)
            if frame.contains(CGPoint(x: frame.midX, y: point.y)) {
                result = peerId
            }
        }
        return result
    }

    @objc private func pan(_ recognizer: UIPanGestureRecognizer) {
        guard let view = recognizer.view else {
            return
        }
        switch recognizer.state {
        case .began:
            self.touched = []
            self.mode = nil
            fallthrough
        case .changed:
            let point = recognizer.location(in: view)
            guard let peerId = self.peerId(at: point, in: view), !self.touched.contains(peerId) else {
                return
            }
            if self.mode == nil {
                self.mode = !self.isSelected(peerId)
            }
            self.touched.insert(peerId)
            if let mode = self.mode, self.isSelected(peerId) != mode {
                self.setSelected(peerId, mode)
            }
        default:
            self.touched = []
            self.mode = nil
        }
    }
}
