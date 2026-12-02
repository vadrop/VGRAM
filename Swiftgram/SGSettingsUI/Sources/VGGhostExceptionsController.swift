import SGSimpleSettings
import AccountContext
import Display
import Foundation
import ItemListUI
import PresentationDataUtils
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import UIKit

// MARK: VGRAM — chats ghost mode leaves alone (VGGhostExceptions): there reading, typing, "listened" and sending
// work as usual, and while such a chat is open you show online. Add a chat with the button, tap one to remove it.
private final class VGGhostExceptionsArguments {
    let add: () -> Void
    let remove: (EnginePeer.Id, String) -> Void

    init(add: @escaping () -> Void, remove: @escaping (EnginePeer.Id, String) -> Void) {
        self.add = add
        self.remove = remove
    }
}

private enum VGGhostExceptionsEntry: ItemListNodeEntry {
    case info(String)
    case add(String)
    case peer(index: Int, peerId: EnginePeer.Id, title: String)

    var section: ItemListSectionId {
        switch self {
        case .info, .add:
            return 0
        case .peer:
            return 1
        }
    }

    var stableId: Int {
        switch self {
        case .info:
            return Int.min
        case .add:
            return Int.min + 1
        case let .peer(index, _, _):
            return index
        }
    }

    static func ==(lhs: VGGhostExceptionsEntry, rhs: VGGhostExceptionsEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.info(l), .info(r)):
            return l == r
        case let (.add(l), .add(r)):
            return l == r
        case let (.peer(li, lp, lt), .peer(ri, rp, rt)):
            return li == ri && lp == rp && lt == rt
        default:
            return false
        }
    }

    static func <(lhs: VGGhostExceptionsEntry, rhs: VGGhostExceptionsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGGhostExceptionsArguments
        switch self {
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .add(text):
            return ItemListActionItem(presentationData: presentationData, title: text, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.add()
            })
        case let .peer(_, peerId, title):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: "", sectionId: self.section, style: .blocks, action: {
                arguments.remove(peerId, title)
            })
        }
    }
}

public func vgGhostExceptionsController(context: AccountContext) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    var pushControllerImpl: ((ViewController) -> Void)?

    let arguments = VGGhostExceptionsArguments(add: {
        let controller = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.excludeSecretChats, .excludeSavedMessages, .excludeChannels]))
        controller.peerSelected = { [weak controller] peer, _ in
            VGGhostExceptions.set(peer.id.toInt64(), excepted: true)
            controller?.dismiss()
        }
        pushControllerImpl?(controller)
    }, remove: { peerId, title in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let lang = presentationData.strings.baseLanguageCode
        let actionSheet = ActionSheetController(presentationData: presentationData)
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: [
                ActionSheetTextItem(title: title),
                ActionSheetButtonItem(title: lang == "ru" ? "Убрать из исключений" : "Remove from exceptions", color: .destructive, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    VGGhostExceptions.set(peerId.toInt64(), excepted: false)
                })
            ]),
            ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                })
            ])
        ])
        presentControllerImpl?(actionSheet)
    })

    let changes = Signal<[EnginePeer.Id], NoError> { subscriber in
        subscriber.putNext(VGGhostExceptions.peerIds.map { EnginePeer.Id($0) })
        let observer = NotificationCenter.default.addObserver(forName: VGGhostExceptions.changedNotification, object: nil, queue: .main, using: { _ in
            subscriber.putNext(VGGhostExceptions.peerIds.map { EnginePeer.Id($0) })
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    let peers = changes
    |> mapToSignal { peerIds -> Signal<[(EnginePeer.Id, String)], NoError> in
        return context.engine.data.get(EngineDataMap(peerIds.map(TelegramEngine.EngineData.Item.Peer.Peer.init(id:))))
        |> map { result -> [(EnginePeer.Id, String)] in
            return peerIds.map { peerId in
                let title = (result[peerId] ?? nil)?.displayTitle(strings: context.sharedContext.currentPresentationData.with { $0 }.strings, displayOrder: .firstLast) ?? "\(peerId.id._internalGetInt64Value())"
                return (peerId, title)
            }
        }
    }

    let signal = combineLatest(queue: Queue.mainQueue(), context.sharedContext.presentationData, peers)
    |> map { presentationData, peers -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let presentationData = vadoGramMonochrome(presentationData)
        let ru = presentationData.strings.baseLanguageCode == "ru"
        var entries: [VGGhostExceptionsEntry] = []
        entries.append(.info(ru ? "В этих чатах режим призрака не работает: прочтение, «печатает», прослушивание и отправка как обычно. Пока такой чат открыт, ты в сети: Telegram показывает онлайн сразу всем, не одному человеку." : "Ghost mode leaves these chats alone: reading, typing, listening and sending work as usual. While such a chat is open you are online: Telegram shows online to everyone at once, not to one person."))
        entries.append(.add(ru ? "Добавить чат" : "Add a chat"))
        for (index, peer) in peers.enumerated() {
            entries.append(.peer(index: index, peerId: peer.0, title: peer.1))
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(ru ? "Исключения призрака" : "Ghost exceptions"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root), with: nil)
    }
    pushControllerImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    return controller
}
