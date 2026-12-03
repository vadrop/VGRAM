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

// MARK: VGram — bookmarks (from AyuGram by mapix): messages saved from the message menu into a local list,
// newest first. A tap opens the message in its chat. Kept on this device only.
public let vgBookmarksChangedNotification = Notification.Name("vadogram.bookmarksChanged")
private let vgBookmarksKey = "vadogram.bookmarks"

public struct VGBookmark: Equatable {
    public let messageId: EngineMessage.Id
    public let text: String
    public let added: Int32
}

public func vgBookmarks() -> [VGBookmark] {
    let list = UserDefaults.standard.array(forKey: vgBookmarksKey) as? [[String: Any]] ?? []
    return list.compactMap { item in
        guard let peer = (item["p"] as? NSNumber)?.int64Value, let namespace = (item["n"] as? NSNumber)?.int32Value, let id = (item["i"] as? NSNumber)?.int32Value else {
            return nil
        }
        return VGBookmark(messageId: EngineMessage.Id(peerId: EnginePeer.Id(peer), namespace: namespace, id: id), text: item["t"] as? String ?? "", added: (item["a"] as? NSNumber)?.int32Value ?? 0)
    }
}

public func vgIsBookmarked(_ messageId: EngineMessage.Id) -> Bool {
    return vgBookmarks().contains(where: { $0.messageId == messageId })
}

public func vgToggleBookmark(messageId: EngineMessage.Id, text: String) {
    var list = UserDefaults.standard.array(forKey: vgBookmarksKey) as? [[String: Any]] ?? []
    let matches: ([String: Any]) -> Bool = { item in
        return (item["p"] as? NSNumber)?.int64Value == messageId.peerId.toInt64() && (item["n"] as? NSNumber)?.int32Value == messageId.namespace && (item["i"] as? NSNumber)?.int32Value == messageId.id
    }
    if list.contains(where: matches) {
        list.removeAll(where: matches)
    } else {
        list.insert(["p": messageId.peerId.toInt64(), "n": messageId.namespace, "i": messageId.id, "t": String(text.prefix(1000)), "a": Int32(Date().timeIntervalSince1970)], at: 0)
        if list.count > 1000 {
            list.removeLast(list.count - 1000)
        }
    }
    UserDefaults.standard.set(list, forKey: vgBookmarksKey)
    NotificationCenter.default.post(name: vgBookmarksChangedNotification, object: nil)
}

private final class VGBookmarksArguments {
    let open: (EngineMessage.Id) -> Void
    let remove: (EngineMessage.Id) -> Void

    init(open: @escaping (EngineMessage.Id) -> Void, remove: @escaping (EngineMessage.Id) -> Void) {
        self.open = open
        self.remove = remove
    }
}

private enum VGBookmarksEntry: ItemListNodeEntry {
    case info(String)
    case row(index: Int, id: EngineMessage.Id, label: String, text: String)

    var section: ItemListSectionId {
        switch self {
        case .info:
            return 0
        case .row:
            return 1
        }
    }

    var stableId: Int64 {
        switch self {
        case .info:
            return Int64.min
        case let .row(_, id, _, _):
            return id.peerId.toInt64() &* 31 &+ Int64(id.id)
        }
    }

    static func <(lhs: VGBookmarksEntry, rhs: VGBookmarksEntry) -> Bool {
        switch (lhs, rhs) {
        case (.info, _):
            return true
        case (.row, .info):
            return false
        case let (.row(l, _, _, _), .row(r, _, _, _)):
            return l < r
        }
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGBookmarksArguments
        switch self {
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .row(_, id, label, text):
            return ItemListTextWithLabelItem(presentationData: presentationData, label: label, text: text, style: .blocks, enabledEntityTypes: [], multiline: true, sectionId: self.section, action: {
                arguments.open(id)
            }, longTapAction: {
                arguments.remove(id)
            })
        }
    }
}

public func vgBookmarksController(context: AccountContext) -> ViewController {
    var navigationControllerImpl: (() -> NavigationController?)?
    var presentControllerImpl: ((ViewController) -> Void)?

    let arguments = VGBookmarksArguments(open: { id in
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: id.peerId))
        |> deliverOnMainQueue).start(next: { peer in
            guard let peer, let navigationController = navigationControllerImpl?() else {
                return
            }
            context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), subject: .message(id: .id(id), highlight: ChatControllerSubject.MessageHighlight(quote: nil), timecode: nil, setupReply: false), keepStack: .always))
        })
    }, remove: { id in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        presentControllerImpl?(textAlertController(context: context, title: nil, text: ru ? "Убрать из закладок?" : "Remove from bookmarks?", actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: ru ? "Убрать" : "Remove", action: {
                vgToggleBookmark(messageId: id, text: "")
            })
        ]))
    })

    let bookmarksSignal = Signal<[VGBookmark], NoError> { subscriber in
        subscriber.putNext(vgBookmarks())
        let observer = NotificationCenter.default.addObserver(forName: vgBookmarksChangedNotification, object: nil, queue: .main, using: { _ in
            subscriber.putNext(vgBookmarks())
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    |> mapToSignal { bookmarks -> Signal<([VGBookmark], [EnginePeer.Id: EnginePeer]), NoError> in
        let ids = Array(Set(bookmarks.map { $0.messageId.peerId }))
        return context.engine.data.get(EngineDataMap(ids.map(TelegramEngine.EngineData.Item.Peer.Peer.init(id:))))
        |> map { peers -> ([VGBookmark], [EnginePeer.Id: EnginePeer]) in
            var result: [EnginePeer.Id: EnginePeer] = [:]
            for (id, peer) in peers {
                if let peer {
                    result[id] = peer
                }
            }
            return (bookmarks, result)
        }
    }

    let signal = combineLatest(queue: Queue.mainQueue(), context.sharedContext.presentationData, bookmarksSignal)
    |> map { presentationData, data -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let presentationData = vadoGramMonochrome(presentationData)
        let (bookmarks, peers) = data
        let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .short
        dateFormatter.timeStyle = .short
        var entries: [VGBookmarksEntry] = []
        // MARK: VGRAM — no grey how-to text over the list (item 221); only the empty screen says what to do
        if bookmarks.isEmpty {
            entries.append(.info(ru ? "Закладок пока нет. Добавь сообщение через его меню: «В закладки»." : "No bookmarks yet. Add a message from its menu: \"Bookmark\"."))
        }
        for (index, bookmark) in bookmarks.enumerated() {
            let title = peers[bookmark.messageId.peerId]?.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) ?? (ru ? "Чат" : "Chat")
            let label = title + " · " + dateFormatter.string(from: Date(timeIntervalSince1970: Double(bookmark.added)))
            let text = bookmark.text.isEmpty ? (ru ? "Медиа или сообщение без текста" : "Media or a message without text") : bookmark.text
            entries.append(.row(index: index, id: bookmark.messageId, label: label, text: text))
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(ru ? "Закладки" : "Bookmarks"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    navigationControllerImpl = { [weak controller] in
        return controller?.navigationController as? NavigationController
    }
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root), with: nil)
    }
    return controller
}
