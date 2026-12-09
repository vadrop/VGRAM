// MARK: VadoGram — the mod's main screen: categories with black-and-white icons, ViPN and links.
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import SGStrings
import ItemListUI
import UndoUI
import SGSimpleSettings

// MARK: VGRAM — every open VGRAM menu, so a shake can tell that you are inside the mod and close it
let vgOpenHubControllers = NSHashTable<ViewController>.weakObjects()

func vadoGramHubController(context: AccountContext) -> ViewController {
    let controller = vadoGramHubListController(context: context)
    vgOpenHubControllers.add(controller)
    // MARK: VGRAM — item 296: when something was changed in the mod's menu, leaving it suggests a restart
    if let listController = controller as? ItemListController {
        var changed = false
        var observers: [NSObjectProtocol] = []
        for name in [AyuGramSettings.didChange, UserDefaults.didChangeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: { _ in
                changed = true
            }))
        }
        Queue.mainQueue().after(0.6, {
            changed = false
        })
        let previous = listController.didDisappear
        listController.didDisappear = { [weak listController] animated in
            previous?(animated)
            guard let listController, listController.navigationController == nil else {
                return
            }
            for observer in observers {
                NotificationCenter.default.removeObserver(observer)
            }
            observers = []
            guard changed else {
                return
            }
            changed = false
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
            let text = ru ? "Настройки сохранены. Чтобы всё точно применилось, рекомендуется перезапустить VGRAM." : "Settings saved. A restart of VGRAM is recommended so everything applies."
            context.sharedContext.mainWindow?.present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: 5.0, customUndoText: nil), elevatedLayout: false, action: { _ in return true }), on: .root)
        }
    }
    return controller
}

private func vadoGramHubListController(context: AccountContext) -> ViewController {
    return vadoGramListController(context: context, title: { _ in
        return "VGRAM"
    }, sections: { locale in
        // MARK: VGram — laid out like AorusGram's menu: the wordmark on top,
        // a few large groups, each row with a bold title, a grey line saying what is inside, and a plain white icon.
        let row: (String, String, String) -> VadoGramListRow = { id, icon, titleKey in
            return .richLink(id: id, icon: icon, title: i18n(titleKey, locale), subtitle: i18n("VGram.Hub.Sub." + id, locale))
        }
        return [
            VadoGramListSection([
                .logo
            ]),
            // MARK: VGRAM — item 273: the search is only the magnifier at the top right (the row here was the same search twice)
            // MARK: VGRAM — sections grouped by subject (item 169): everything about chats in one place
            VadoGramListSection([
                .header(locale.hasPrefix("ru") ? "Чаты" : "Chats"),
                row("ninja", "clock.arrow.circlepath", "VGram.P.Ninja"),
                row("ghost", "vg.ghost", "VGram.P.Ghost"),
                row("messages", "bubble.left.and.bubble.right", "VGram.P.Messages"),
                row("chatList", "list.bullet.rectangle", "VGram.P.ChatList"),
                row("activity", "clock.arrow.circlepath", "VGram.Activity"),
                row("bookmarks", "bookmark", "VGram.Bookmarks"),
                .richLink(id: "hiddenChats", icon: "eye.slash", title: locale.hasPrefix("ru") ? "Скрытые чаты" : "Hidden chats", subtitle: locale.hasPrefix("ru") ? "Чаты, спрятанные из списка, за Face ID" : "Chats hidden from the list, behind Face ID")
            ]),
            VadoGramListSection([
                .header(locale.hasPrefix("ru") ? "Приватность и защита" : "Privacy and protection"),
                row("privacy", "hand.raised", "VGram.P.Privacy"),
                row("security", "lock.shield", "VGram.P.Security")
            ]),
            VadoGramListSection([
                .header(locale.hasPrefix("ru") ? "Звонки и сеть" : "Calls and network"),
                row("calls", "phone", "VGram.P.Calls"),
                row("network", "globe", "VGram.P.Network")
            ]),
            VadoGramListSection([
                .header(locale.hasPrefix("ru") ? "Внешний вид" : "Look"),
                row("appearance", "paintbrush", "VGram.P.Appearance"),
                row("profile", "person.crop.circle", "VGram.P.Profile"),
                row("tabBar", "square.bottomhalf.filled", "VGram.P.TabBar")
            ]),
            VadoGramListSection([
                .header(locale.hasPrefix("ru") ? "Прочее" : "Other"),
                row("ai", "sparkles", "VGram.P.AI"),
                .richLink(id: "spotify", icon: "music.note.list", title: "Spotify", subtitle: locale.hasPrefix("ru") ? "Что играет в Spotify, с текстом песни" : "What Spotify plays, with lyrics"),
                row("backup", "arrow.up.arrow.down", "VGram.P.Backup")
            ]),
            VadoGramListSection([
                .header("ViPN"),
                .richLink(id: "vipnConnect", icon: "bolt", title: i18n("VadoGram.ViPN.Connect", locale), subtitle: i18n("VGram.Hub.Sub.vipnConnect", locale)),
                .richLink(id: "vipnTrial", icon: "gift", title: i18n("VadoGram.ViPN.Trial", locale), subtitle: i18n("VGram.Hub.Sub.vipnTrial", locale)),
                .richLink(id: "vipnChannel", icon: "megaphone", title: i18n("VadoGram.ViPN.Channel", locale), subtitle: i18n("VGram.Hub.Sub.vipnChannel", locale)),
                .footer(i18n("VadoGram.ViPN.Notice", locale))
            ]),
            VadoGramListSection([
                .header(i18n("VadoGram.Hub.Links", locale)),
                .richLink(id: "whatsNew", icon: "sparkles.rectangle.stack", title: i18n("VGram.WhatsNew.Button", locale), subtitle: ""),
                .richLink(id: "channel", icon: "megaphone", title: i18n("VadoGram.Hub.Channel", locale), subtitle: "@VGRAM_iOS"),
                .richLink(id: "chat", icon: "bubble.left", title: i18n("VadoGram.Hub.Chat", locale), subtitle: i18n("VGram.Hub.Sub.chat", locale)),
                .richLink(id: "contact", icon: "paperplane", title: i18n("VadoGram.ContactDeveloper", locale), subtitle: "@vadr0p"),
                .footer(i18n("VadoGram.About.Notice", locale))
            ])
        ]
    }, tap: { id, controller in
        let navigationController = controller?.navigationController as? NavigationController
        let openTelegram: (String) -> Void = { url in
            context.sharedContext.openExternalUrl(context: context, urlContext: .generic, url: url, forceExternal: false, presentationData: context.sharedContext.currentPresentationData.with { $0 }, navigationController: navigationController, dismissInput: {})
        }
        if id == "search" {
            navigationController?.pushViewController(vgSettingsSearchController(context: context))
            return
        }
        let page: VadoGramSettingsPage?
        switch id {
        case "ninja": page = .ninja
        case "ghost": page = .ghost
        case "privacy": page = .privacy
        case "security": page = .security
        case "messages": page = .messages
        case "calls": page = .calls
        case "profile": page = .profile
        case "network": page = .network
        case "chatList": page = .chatList
        case "tabBar": page = .tabBar
        case "appearance": page = .appearance
        case "ai": page = .ai
        case "backup": page = .backup
        default: page = nil
        }
        if let page {
            navigationController?.pushViewController(sgSettingsPageController(context: context, page: page))
            return
        }
        if id == "hiddenChats" {
            vgOpenHiddenChats(context: context, push: { pushed in
                navigationController?.pushViewController(pushed)
            })
            return
        }
        if id == "bookmarks" {
            navigationController?.pushViewController(vgBookmarksController(context: context))
            return
        }
        if id == "activity" {
            navigationController?.pushViewController(vgActivityLogController(context: context))
            return
        }
        switch id {
        case "spotify":
            VGUIHooks.openSpotify?(context, controller)
        case "whatsNew":
            vgPresentWhatsNew(context: context)
        case "vipnConnect", "vipnTrial":
            openTelegram(vadoGramViPNBotURL)
        case "vipnChannel":
            if let url = vadoGramViPNChannelURL {
                openTelegram(url)
            }
        case "channel":
            openTelegram("https://t.me/VGRAM_iOS")
        case "chat":
            openTelegram("https://t.me/VGRAM_iOS?direct")
        case "contact":
            openTelegram("https://t.me/vadr0p")
        default:
            break
        }
    }, toggle: { _, _ in
    }, search: { controller in
        // MARK: VGRAM — the magnifier at the top right opens the settings search too (item 186)
        (controller?.navigationController as? NavigationController)?.pushViewController(vgSettingsSearchController(context: context))
    })
}
