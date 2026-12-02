import SGStrings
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

// MARK: VGram — "Deleted and edited", opened from the button in the chat list header: chats where messages were
// deleted or edited, like the chat list, newest first, and chats where many messages vanished at once (someone
// cleared or deleted the whole chat). A chat opens as a conversation of only its deleted and edited messages.
private final class VGActivityLogArguments {
    let context: AccountContext
    let open: (EnginePeer?, EngineMessage.Id?) -> Void
    let openTrashChat: (EnginePeer, [EngineMessage.Id], String) -> Void
    let clear: () -> Void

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
}

private enum VGActivityLogEntryId: Hashable {
    case info
    case clearedHeader
    case cleared(Int64, Int32)
    case listHeader
    case empty
    case deleted(EngineMessage.Id)
    case edited(EngineMessage.Id, Int32)
    case chat(EnginePeer.Id)
    case clear
}

private enum VGActivityLogEntry: ItemListNodeEntry {
    case info(String)
    case clearedHeader(String)
    case cleared(index: Int, id: VGActivityLogEntryId, chat: EnginePeer?, messageId: EngineMessage.Id?, label: String, text: String)
    case listHeader(String)
    case empty(String)
    case row(index: Int, id: VGActivityLogEntryId, chat: EnginePeer?, messageId: EngineMessage.Id?, label: String, text: String)
    case chat(index: Int, peer: EnginePeer, messageIds: [EngineMessage.Id], text: String, label: String)
    case clear(String)

    var section: ItemListSectionId {
        switch self {
        case .info:
            return VGActivityLogSection.info.rawValue
        case .clearedHeader, .cleared:
            return VGActivityLogSection.cleared.rawValue
        case .listHeader, .empty, .row, .chat:
            return VGActivityLogSection.list.rawValue
        case .clear:
            return VGActivityLogSection.actions.rawValue
        }
    }

    var stableId: VGActivityLogEntryId {
        switch self {
        case .info:
            return .info
        case .clearedHeader:
            return .clearedHeader
        case let .cleared(_, id, _, _, _, _):
            return id
        case .listHeader:
            return .listHeader
        case .empty:
            return .empty
        case let .row(_, id, _, _, _, _):
            return id
        case let .chat(_, peer, _, _, _):
            return .chat(peer.id)
        case .clear:
            return .clear
        }
    }

    private var sortIndex: Int {
        switch self {
        case .info:
            return 0
        case .clearedHeader:
            return 1
        case let .cleared(index, _, _, _, _, _):
            return 2 + index
        case .listHeader:
            return 100000
        case .empty:
            return 100001
        case let .row(index, _, _, _, _, _):
            return 100002 + index
        case let .chat(index, _, _, _, _):
            return 100002 + index
        case .clear:
            return Int.max
        }
    }

    static func <(lhs: VGActivityLogEntry, rhs: VGActivityLogEntry) -> Bool {
        return lhs.sortIndex < rhs.sortIndex
    }

    static func ==(lhs: VGActivityLogEntry, rhs: VGActivityLogEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.info(l), .info(r)), let (.clearedHeader(l), .clearedHeader(r)), let (.listHeader(l), .listHeader(r)), let (.empty(l), .empty(r)), let (.clear(l), .clear(r)):
            return l == r
        case let (.cleared(li, lid, lc, lm, ll, lt), .cleared(ri, rid, rc, rm, rl, rt)):
            return li == ri && lid == rid && lc == rc && lm == rm && ll == rl && lt == rt
        case let (.row(li, lid, lc, lm, ll, lt), .row(ri, rid, rc, rm, rl, rt)):
            return li == ri && lid == rid && lc == rc && lm == rm && ll == rl && lt == rt
        case let (.chat(li, lp, lm, lt, ll), .chat(ri, rp, rm, rt, rl)):
            return li == ri && lp == rp && lm == rm && lt == rt && ll == rl
        default:
            return false
        }
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGActivityLogArguments
        switch self {
        case let .info(text), let .empty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .clearedHeader(text), let .listHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .cleared(_, _, chat, messageId, label, text), let .row(_, _, chat, messageId, label, text):
            return ItemListTextWithLabelItem(presentationData: presentationData, label: label, text: text, style: .blocks, enabledEntityTypes: [], multiline: true, sectionId: self.section, action: {
                arguments.open(chat, messageId)
            })
        case let .chat(_, peer, messageIds, text, label):
            return ItemListPeerItem(presentationData: presentationData, dateTimeFormat: PresentationDateTimeFormat(), nameDisplayOrder: .firstLast, context: arguments.context, peer: peer, presence: nil, text: .text(text, .secondary), label: .badge(label), // MARK: VGRAM — a counter badge, like unread messages
 editing: ItemListPeerItemEditing(editable: false, editing: false, revealed: nil), switchValue: nil, enabled: true, selectable: true, sectionId: self.section, action: {
                arguments.openTrashChat(peer, messageIds, peer.debugDisplayTitle)
            }, setPeerIdWithRevealedOptions: { _, _ in }, removePeer: { _ in })
        case let .clear(text):
            return ItemListActionItem(presentationData: presentationData, title: text, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.clear()
            })
        }
    }
}

private func vgActivityLogEntries(presentationData: PresentationData, deleted: [SGDeletedMessageLogItem], edited: [VGEditLogItem]) -> [VGActivityLogEntry] {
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
    entries.append(.info((ru ? "Всё, что собеседники удалили или изменили, пока у тебя включено сохранение удалённых и истории правок. Нажми на строку, чтобы открыть сообщение в чате. " : "Everything other people deleted or edited while keeping deleted messages and edit history is on. Tap a row to open the message in its chat. ") + countText))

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
        entries.append(.clearedHeader(ru ? "Очищенные и удалённые чаты" : "Cleared and deleted chats"))
        for (index, group) in cleared.prefix(50).enumerated() {
            let text = ru ? "Удалено сразу \(group.count) сообщений: похоже, чат очистили или удалили. Сохранённая переписка открывается по нажатию." : "\(group.count) messages deleted at once: the chat looks cleared or deleted. Tap to open what was kept."
            entries.append(.cleared(index: index, id: .cleared(group.peerId, group.date), chat: group.chat, messageId: group.latest.entry.messageId, label: (ru ? "Чат" : "Chat") + " · " + chatTitle(group.chat) + " · " + dateFormatter.string(from: Date(timeIntervalSince1970: Double(group.date))), text: text))
        }
    }

    // MARK: VGram — one row per chat, like the chat list; a tap opens that chat's deleted and edited messages as a
    // conversation
    entries.append(.listHeader(ru ? "Чаты" : "Chats"))
    struct ChatGroup {
        var peer: EnginePeer?
        var ids: [EngineMessage.Id] = []
        var deleted = 0
        var edited = 0
        var expired = 0
        var lastDate: Int32 = 0
        var lastText = ""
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
    for item in deleted {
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
    let sortedGroups = chatGroups.values.filter { $0.peer != nil }.sorted(by: { $0.lastDate > $1.lastDate })
    if sortedGroups.isEmpty {
        entries.append(.empty(i18n("DeletedLog.Empty", lang)))
    } else {
        let timeFormatter = DateFormatter()
        timeFormatter.dateStyle = .short
        timeFormatter.timeStyle = .short
        for (index, group) in sortedGroups.prefix(500).enumerated() {
            guard let peer = group.peer else {
                continue
            }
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
            let badgeCount = group.deleted > 0 ? group.deleted : group.edited + group.expired
            entries.append(.chat(index: index, peer: peer, messageIds: group.ids, text: text, label: "\(badgeCount)"))
        }
        entries.append(.clear(i18n("DeletedLog.Clear", lang)))
    }
    return entries
}

public func vgActivityLogController(context: AccountContext) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    var navigationControllerImpl: (() -> NavigationController?)?

    vgMarkActivitySeen()

    let arguments = VGActivityLogArguments(context: context, open: { chat, messageId in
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
        presentControllerImpl?(textAlertController(context: context, title: nil, text: i18n("DeletedLog.Clear.Confirm", lang), actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: i18n("DeletedLog.Clear", lang), action: {
                let _ = sgClearDeletedMessagesLog(account: context.account).start()
                vgClearEditLog()
            })
        ]))
    })

    let signal = combineLatest(queue: Queue.mainQueue(), context.sharedContext.presentationData, sgDeletedMessagesLog(account: context.account), vgEditLog(account: context.account))
    |> map { presentationData, deleted, edited -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let presentationData = vadoGramMonochrome(presentationData)
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(ru ? "Удалённые и изменённые" : "Deleted and edited"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: vgActivityLogEntries(presentationData: presentationData, deleted: deleted, edited: edited), style: .blocks)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root), with: nil)
    }
    navigationControllerImpl = { [weak controller] in
        return controller?.navigationController as? NavigationController
    }
    return controller
}
