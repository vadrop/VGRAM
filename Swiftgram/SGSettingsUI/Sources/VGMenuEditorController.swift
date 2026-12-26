// MARK: VGRAM — «Меню»: turn items of the long-press menus on or off and lift the ones you use most to the top.
// Three menus: holding a message, holding a chat in the list, holding the Chats tab. A menu lists the items it has
// shown at least once, so open it once first.
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import ContextUI
import UndoUI
import SGStrings

private final class VGMenuEditorArguments {
    let toggle: (String, Bool) -> Void
    let lift: (String) -> Void
    let reset: () -> Void
    let open: (String) -> Void

    init(toggle: @escaping (String, Bool) -> Void, lift: @escaping (String) -> Void, reset: @escaping () -> Void, open: @escaping (String) -> Void) {
        self.toggle = toggle
        self.lift = lift
        self.reset = reset
        self.open = open
    }
}

private enum VGMenuEditorEntry: ItemListNodeEntry {
    case info(String)
    case menu(Int, String, String, String)
    case item(Int, String, Bool)
    case reset(String)

    var section: ItemListSectionId {
        switch self {
        case .info:
            return 0
        case .menu:
            return 1
        case .item:
            return 2
        case .reset:
            return 3
        }
    }

    var stableId: Int {
        switch self {
        case .info:
            return 0
        case let .menu(index, _, _, _):
            return 10 + index
        case let .item(index, _, _):
            return 100 + index
        case .reset:
            return 100000
        }
    }

    static func <(lhs: VGMenuEditorEntry, rhs: VGMenuEditorEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    static func ==(lhs: VGMenuEditorEntry, rhs: VGMenuEditorEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.info(l), .info(r)), let (.reset(l), .reset(r)):
            return l == r
        case let (.menu(li, lk, lt, ld), .menu(ri, rk, rt, rd)):
            return li == ri && lk == rk && lt == rt && ld == rd
        case let (.item(li, lt, lv), .item(ri, rt, rv)):
            return li == ri && lt == rt && lv == rv
        default:
            return false
        }
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGMenuEditorArguments
        switch self {
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .menu(_, key, title, detail):
            return ItemListDisclosureItem(presentationData: presentationData, title: title, label: detail, sectionId: self.section, style: .blocks, action: {
                arguments.open(key)
            })
        case let .item(_, title, value):
            return ItemListSwitchItem(presentationData: presentationData, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(title, value)
            }, action: {
                arguments.lift(title)
            })
        case let .reset(text):
            return ItemListActionItem(presentationData: presentationData, title: text, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.reset()
            })
        }
    }
}

private func vgMenuTitle(_ menu: String, ru: Bool) -> String {
    switch menu {
    case "message":
        return ru ? "Удержание сообщения" : "Holding a message"
    case "chat":
        return ru ? "Удержание чата в списке" : "Holding a chat in the list"
    default:
        return ru ? "Удержание вкладки «Чаты»" : "Holding the Chats tab"
    }
}

public func vgMenuEditorController(context: AccountContext, menu: String? = nil) -> ViewController {
    var pushImpl: ((ViewController) -> Void)?
    var presentImpl: ((ViewController) -> Void)?
    let refresh = ValuePromise<Int>(0, ignoreRepeated: false)
    var counter = 0
    func update() {
        counter += 1
        refresh.set(counter)
    }
    let ru = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.hasPrefix("ru")

    let arguments = VGMenuEditorArguments(toggle: { title, value in
        guard let menu else {
            return
        }
        vgSetMenuItem(menu, title: title, hidden: !value)
        update()
    }, lift: { title in
        guard let menu else {
            return
        }
        var order = vgMenuOrder(menu).filter { $0 != title }
        order.insert(title, at: 0)
        vgSetMenuOrder(menu, order)
        update()
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        presentImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: ru ? "«\(title)» теперь выше остальных в своей группе" : "«\(title)» now comes first in its group", timeout: 2.0, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
    }, reset: {
        guard let menu else {
            return
        }
        UserDefaults.standard.removeObject(forKey: vgMenuHiddenKey(menu))
        UserDefaults.standard.removeObject(forKey: vgMenuOrderKey(menu))
        update()
    }, open: { key in
        pushImpl?(vgMenuEditorController(context: context, menu: key))
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, refresh.get())
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        var entries: [VGMenuEditorEntry] = []
        if let menu {
            let hidden = vgMenuHiddenItems(menu)
            let order = vgMenuOrder(menu)
            var items = vgMenuSeenItems(menu)
            if menu == "chat" {
                let locale = presentationData.strings.baseLanguageCode
                let chatActions = [
                    ru ? "Скрыть чат" : "Hide chat",
                    ru ? "Посмотреть удалённые сообщения" : "View deleted messages",
                    ru ? "Прочитать локально" : "Read locally",
                    i18n("VadoGram.ChatLock.Lock", locale),
                    i18n("VadoGram.ChatLock.Unlock", locale),
                    i18n("VGram.SendReadReceipt", locale)
                ]
                for action in chatActions where !items.contains(action) { items.append(action) }
            }
            items.sort(by: { lhs, rhs in
                let l = order.firstIndex(of: lhs) ?? Int.max
                let r = order.firstIndex(of: rhs) ?? Int.max
                return l < r
            })
            if items.isEmpty {
                entries.append(.info(ru ? "Пока пусто: открой это меню хотя бы раз (удержи сообщение, чат или вкладку «Чаты»), и его пункты появятся здесь." : "Nothing yet: open this menu once (hold a message, a chat or the Chats tab) and its items show up here."))
            } else {
                entries.append(.info(ru ? "Выключи пункты, которые не нужны. Нажми на название, чтобы поднять пункт выше остальных в его группе." : "Turn off the items you don't need. Tap a name to lift it above the others in its group."))
                for (index, title) in items.enumerated() {
                    entries.append(.item(index, title, !hidden.contains(title)))
                }
                entries.append(.reset(ru ? "Вернуть как было" : "Reset"))
            }
        } else {
            entries.append(.info(ru ? "Какие пункты показывать в меню по удержанию и в каком порядке." : "Which items the long-press menus show, and in what order."))
            for (index, key) in vgMenuKinds.enumerated() {
                let hiddenCount = vgMenuHiddenItems(key).count
                let detail = hiddenCount > 0 ? (ru ? "скрыто \(hiddenCount)" : "\(hiddenCount) hidden") : ""
                entries.append(.menu(index, key, vgMenuTitle(key, ru: ru), detail))
            }
        }
        let title = menu.flatMap { vgMenuTitle($0, ru: ru) } ?? (ru ? "Меню" : "Menus")
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    presentImpl = { [weak controller] c in
        controller?.present(c, in: .current)
    }
    // The hub's menu counts change after editing; refresh when shown again
    controller.didAppear = { _ in
        update()
    }
    return controller
}
