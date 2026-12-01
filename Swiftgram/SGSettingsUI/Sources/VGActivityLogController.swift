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

// MARK: VGram — "Deleted and edited", opened from the button in the chat list header: one list of messages
// that were deleted or edited, newest first, and chats where many messages vanished at once (someone cleared
// or deleted the whole chat). Tapping a row opens the chat at that message while it is still stored.
private final class VGActivityLogArguments {
    let open: (EnginePeer?, EngineMessage.Id?) -> Void
    let clear: () -> Void

    init(open: @escaping (EnginePeer?, EngineMessage.Id?) -> Void, clear: @escaping () -> Void) {
        self.open = open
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
    case clear
}

private enum VGActivityLogEntry: ItemListNodeEntry {
    case info(String)
    case clearedHeader(String)
    case cleared(index: Int, id: VGActivityLogEntryId, chat: EnginePeer?, messageId: EngineMessage.Id?, label: String, text: String)
    case listHeader(String)
    case empty(String)
    case row(index: Int, id: VGActivityLogEntryId, chat: EnginePeer?, messageId: EngineMessage.Id?, label: String, text: String)
    case clear(String)

    var section: ItemListSectionId {
        switch self {
        case .info:
            return VGActivityLogSection.info.rawValue
        case .clearedHeader, .cleared:
            return VGActivityLogSection.cleared.rawValue
        case .listHeader, .empty, .row:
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
    entries.append(.info(ru ? "Всё, что собеседники удалили или изменили, пока у тебя включено сохранение удалённых и истории правок. Нажми на строку, чтобы открыть сообщение в чате." : "Everything other people deleted or edited while keeping deleted messages and edit history is on. Tap a row to open the message in its chat."))

    // Many messages of one chat deleted within a few seconds: the chat was cleared or deleted.
    var groups: [(chat: EnginePeer?, peerId: Int64, latest: SGDeletedMessageLogItem, count: Int, date: Int32)] = []
    for item in deleted {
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

    entries.append(.listHeader(ru ? "Удалённые и изменённые сообщения" : "Deleted and edited messages"))
    var rows: [(date: Int32, entry: VGActivityLogEntry)] = []
    for item in deleted {
        var text = item.entry.text
        if !item.entry.mediaKind.isEmpty {
            let mediaLabel = "[" + i18n("DeletedLog.Media.\(item.entry.mediaKind)", lang) + "]"
            text = text.isEmpty ? mediaLabel : mediaLabel + " " + text
        }
        if text.isEmpty {
            text = i18n("DeletedLog.NoText", lang)
        }
        rows.append((date: item.entry.deletedDate, entry: VGActivityLogEntry.row(index: 0, id: .deleted(item.entry.messageId), chat: item.chat, messageId: item.entry.messageId, label: label(ru ? "Удалено" : "Deleted", chat: item.chat, author: item.author, date: item.entry.deletedDate), text: short(text))))
    }
    for item in edited {
        let text = (ru ? "Было: " : "Was: ") + short(item.entry.oldText) + "\n" + (ru ? "Стало: " : "Now: ") + short(item.entry.newText)
        rows.append((date: item.entry.date, entry: VGActivityLogEntry.row(index: 0, id: .edited(item.entry.messageId, item.entry.date), chat: item.chat, messageId: item.entry.messageId, label: label(ru ? "Изменено" : "Edited", chat: item.chat, author: item.author, date: item.entry.date), text: text)))
    }
    rows.sort(by: { $0.date > $1.date })
    if rows.isEmpty {
        entries.append(.empty(i18n("DeletedLog.Empty", lang)))
    } else {
        var seen = Set<VGActivityLogEntryId>()
        for (index, row) in rows.prefix(400).enumerated() {
            if case let .row(_, id, chat, messageId, label, text) = row.entry, !seen.contains(id) {
                seen.insert(id)
                entries.append(.row(index: index, id: id, chat: chat, messageId: messageId, label: label, text: text))
            }
        }
        entries.append(.clear(i18n("DeletedLog.Clear", lang)))
    }
    return entries
}

public func vgActivityLogController(context: AccountContext) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    var navigationControllerImpl: (() -> NavigationController?)?

    vgMarkActivitySeen()

    let arguments = VGActivityLogArguments(open: { chat, messageId in
        guard let chat, let navigationController = navigationControllerImpl?() else {
            return
        }
        var subject: ChatControllerSubject?
        if let messageId {
            subject = .message(id: .id(messageId), highlight: ChatControllerSubject.MessageHighlight(quote: nil), timecode: nil, setupReply: false)
        }
        context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(chat), subject: subject, keepStack: .always))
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
