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
import ItemListPeerItem
import LocalAuthentication

// MARK: VGRAM — "Hidden chats" (item 168): the chats taken out of the chat list with "Hide chat" in their menu.
// The list opens only after Face ID or the phone's passcode. A tap opens the chat; a swipe left (or "Show in the
// list") brings it back to the chat list and turns its notifications back on if hiding muted them.
// Named "Hidden chats" so it isn't confused with Telegram's own end-to-end "Secret chats".
private final class VGHiddenChatsArguments {
    let context: AccountContext
    let open: (EnginePeer) -> Void
    let unhide: (EnginePeer) -> Void
    var backgroundObserver: NSObjectProtocol?

    deinit {
        if let backgroundObserver { NotificationCenter.default.removeObserver(backgroundObserver) }
    }

    init(context: AccountContext, open: @escaping (EnginePeer) -> Void, unhide: @escaping (EnginePeer) -> Void) {
        self.context = context
        self.open = open
        self.unhide = unhide
    }
}

private enum VGHiddenChatsEntryId: Hashable {
    case info
    case empty
    case peer(EnginePeer.Id)
}

private enum VGHiddenChatsEntry: ItemListNodeEntry {
    case info(String)
    case empty(String)
    case peer(index: Int, peer: EnginePeer, text: String)

    var section: ItemListSectionId {
        switch self {
        case .info:
            return 0
        case .empty, .peer:
            return 1
        }
    }

    var stableId: VGHiddenChatsEntryId {
        switch self {
        case .info:
            return .info
        case .empty:
            return .empty
        case let .peer(_, peer, _):
            return .peer(peer.id)
        }
    }

    private var sortIndex: Int {
        switch self {
        case .info:
            return 0
        case .empty:
            return 1
        case let .peer(index, _, _):
            return 2 + index
        }
    }

    static func <(lhs: VGHiddenChatsEntry, rhs: VGHiddenChatsEntry) -> Bool {
        return lhs.sortIndex < rhs.sortIndex
    }

    static func ==(lhs: VGHiddenChatsEntry, rhs: VGHiddenChatsEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.info(l), .info(r)), let (.empty(l), .empty(r)):
            return l == r
        case let (.peer(li, lp, lt), .peer(ri, rp, rt)):
            return li == ri && lp == rp && lt == rt
        default:
            return false
        }
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGHiddenChatsArguments
        switch self {
        case let .info(text), let .empty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .peer(_, peer, text):
            return ItemListPeerItem(presentationData: presentationData, dateTimeFormat: PresentationDateTimeFormat(), nameDisplayOrder: .firstLast, context: arguments.context, peer: peer, presence: nil, text: .text(text, .secondary), label: .none, editing: ItemListPeerItemEditing(editable: true, editing: false, revealed: nil), switchValue: nil, enabled: true, selectable: true, sectionId: self.section, action: {
                arguments.open(peer)
            }, setPeerIdWithRevealedOptions: { _, _ in }, removePeer: { _ in
                arguments.unhide(peer)
            }, contextAction: { _, _ in
                arguments.unhide(peer)
            })
        }
    }
}

private func vgHiddenChatsList(context: AccountContext) -> ViewController {
    var navigationControllerImpl: (() -> NavigationController?)?
    var presentControllerImpl: ((ViewController) -> Void)?
    let accountPeerId = context.account.peerId.toInt64()
    let reload = ValuePromise<Int>(0, ignoreRepeated: false)
    var reloadCount = 0

    let arguments = VGHiddenChatsArguments(context: context, open: { peer in
        guard let navigationController = navigationControllerImpl?() else {
            return
        }
        context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), keepStack: .always))
    }, unhide: { peer in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        presentControllerImpl?(textAlertController(context: context, title: nil, text: ru ? "Вернуть «\(peer.debugDisplayTitle)» в список чатов?" : "Bring «\(peer.debugDisplayTitle)» back to the chat list?", actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .defaultAction, title: ru ? "Вернуть" : "Bring back", action: {
                VadoGramSettings.setChatHidden(accountPeerId: accountPeerId, peerId: peer.id.toInt64(), hidden: false)
                let mutedKey = "vadogram.hiddenChatsMuted.\(accountPeerId)"
                var muted = Set((UserDefaults.standard.array(forKey: mutedKey) as? [NSNumber] ?? []).map { $0.int64Value })
                if muted.contains(peer.id.toInt64()) {
                    muted.remove(peer.id.toInt64())
                    UserDefaults.standard.set(muted.map { NSNumber(value: $0) }, forKey: mutedKey)
                    let _ = context.engine.peers.updatePeerMuteSetting(peerId: peer.id, threadId: nil, muteInterval: nil).start()
                }
                reloadCount += 1
                reload.set(reloadCount)
            })
        ]))
    })

    let peers = reload.get()
    |> mapToSignal { _ -> Signal<[EnginePeer], NoError> in
        let ids = VadoGramSettings.hiddenChats(accountPeerId: accountPeerId).map { EnginePeer.Id($0) }
        return context.engine.data.get(EngineDataList(ids.map(TelegramEngine.EngineData.Item.Peer.Peer.init)))
        |> map { peers -> [EnginePeer] in
            return peers.compactMap { $0 }.sorted(by: { $0.debugDisplayTitle < $1.debugDisplayTitle })
        }
    }

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, peers)
    |> map { presentationData, peers -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        var entries: [VGHiddenChatsEntry] = [.info(ru ? "Чаты, которые ты скрыл из списка. Их уведомления выключены. Нажми, чтобы открыть; смахни влево или зажми, чтобы вернуть в список." : "Chats you hid from the list. Their notifications are off. Tap to open; swipe left or press and hold to bring one back.")]
        if peers.isEmpty {
            entries.append(.empty(ru ? "Скрытых чатов нет. Зажми чат в списке и выбери «Скрыть чат»." : "No hidden chats. Press and hold a chat in the list and pick \"Hide chat\"."))
        }
        for (index, peer) in peers.enumerated() {
            let kind: String
            switch peer {
            case .user:
                kind = ru ? "личный чат" : "private chat"
            case .legacyGroup:
                kind = ru ? "группа" : "group"
            case let .channel(channel):
                if case .broadcast = channel.info {
                    kind = ru ? "канал" : "channel"
                } else {
                    kind = ru ? "группа" : "group"
                }
            case .secretChat:
                kind = ru ? "секретный чат" : "secret chat"
            default:
                kind = ru ? "чат" : "chat"
            }
            entries.append(.peer(index: index, peer: peer, text: kind))
        }
        let add = ItemListNavigationButton(content: .text(ru ? "Добавить" : "Add"), style: .regular, enabled: true, action: {
            guard let navigation = navigationControllerImpl?() else { return }
            let picker = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.excludeDisabled]))
            picker.peerSelected = { [weak picker] peer, _ in
                picker?.dismiss()
                let id = peer.id
                guard id != context.account.peerId else { return }
                let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.NotificationSettings(id: id))
                    |> deliverOnMainQueue).startStandalone(next: { settings in
                    guard !VadoGramSettings.hiddenChats(accountPeerId: accountPeerId).contains(id.toInt64()) else { return }
                    VadoGramSettings.setChatHidden(accountPeerId: accountPeerId, peerId: id.toInt64(), hidden: true)
                    let alreadyMuted: Bool
                    if case let .muted(until) = settings.muteState {
                        alreadyMuted = Double(until) > Date().timeIntervalSince1970
                    } else {
                        alreadyMuted = false
                    }
                    if !alreadyMuted {
                        let key = "vadogram.hiddenChatsMuted.\(accountPeerId)"
                        var muted = (UserDefaults.standard.array(forKey: key) as? [NSNumber]) ?? []
                        muted.append(NSNumber(value: id.toInt64()))
                        UserDefaults.standard.set(muted, forKey: key)
                        let _ = context.engine.peers.updatePeerMuteSetting(peerId: id, threadId: nil, muteInterval: Int32.max).startStandalone()
                    }
                    reloadCount += 1
                    reload.set(reloadCount)
                })
            }
            navigation.pushViewController(picker)
        })
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(ru ? "Скрытые чаты" : "Hidden chats"), leftNavigationButton: nil, rightNavigationButton: add, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    navigationControllerImpl = { [weak controller] in
        arguments.backgroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak controller] _ in
        guard let controller, let navigation = controller.navigationController as? NavigationController,
              let index = navigation.viewControllers.firstIndex(where: { $0 === controller }), index > 0 else { return }
        navigation.setViewControllers(Array(navigation.viewControllers.prefix(index)), animated: false)
    }
    return controller?.navigationController as? NavigationController
    }
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root), with: nil)
    }
    return controller
}

/// Opens "Hidden chats" after Face ID or the passcode (nothing is shown if the check fails).
public func vgOpenHiddenChats(context: AccountContext, push: @escaping (ViewController) -> Void) {
    let ru = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.hasPrefix("ru")
    let authContext = LAContext()
    var error: NSError?
    guard authContext.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let message = ru ? "Включи код-пароль в настройках iPhone для доступа к скрытым чатам." : "Set a device passcode to open hidden chats."
        let alert = textAlertController(context: context, title: nil, text: message, actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})])
        context.sharedContext.mainWindow?.present(alert, on: .root)
        return
    }
    authContext.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: ru ? "Открыть скрытые чаты" : "Open hidden chats", reply: { success, _ in
        DispatchQueue.main.async {
            if success {
                push(vgHiddenChatsList(context: context))
            }
        }
    })
}
