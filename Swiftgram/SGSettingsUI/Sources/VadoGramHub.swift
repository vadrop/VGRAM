// MARK: VadoGram — the mod's main screen: privacy, appearance, chats, tools and links.
import Foundation
import UIKit
import Display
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
    // Compare mod preferences on exit. Background writes and the live story switch
    // should not prompt for a restart, and a dismissed controller needs no observers.
    if let listController = controller as? ItemListController {
        let original = vgRestartPreferences()
        let previous = listController.didDisappear
        listController.didDisappear = { [weak listController] animated in
            previous?(animated)
            guard let listController, listController.navigationController == nil,
                  !original.isEqual(vgRestartPreferences()) else {
                return
            }
            let data = context.sharedContext.currentPresentationData.with { $0 }
            let ru = data.strings.baseLanguageCode.hasPrefix("ru")
            let text = ru ? "Настройки сохранены. Часть изменений применится после перезапуска VGRAM." : "Settings saved. Some changes take effect after restarting VGRAM."
            context.sharedContext.mainWindow?.present(UndoOverlayController(presentationData: data, content: .info(title: nil, text: text, timeout: 4.0, customUndoText: nil), elevatedLayout: false, action: { _ in return true }), on: .root)
        }
    }
    return controller
}

private func vgRestartPreferences() -> NSDictionary {
    let keys = Set(SGSimpleSettings.Keys.allCases.map { $0.rawValue })
    return UserDefaults.standard.dictionaryRepresentation().filter { key, value in
        if key == SGSimpleSettings.Keys.storyStealthMode.rawValue {
            return false
        }
        return keys.contains(key) || (key.hasPrefix("vadogram.") && value is Bool)
    } as NSDictionary
}

func vgStoryViewTitle(_ locale: String) -> String {
    return locale.hasPrefix("ru") ? "Скрывать просмотр историй" : "Hide story views"
}

private func vadoGramHubListController(context: AccountContext) -> ViewController {
    return vadoGramListController(context: context, title: { _ in
        return "VGRAM"
    }, sections: { locale in
        let ru = locale.hasPrefix("ru")
        let row: (String, String, String) -> VadoGramListRow = { id, icon, titleKey in
            return .richLink(id: id, icon: icon, title: i18n(titleKey, locale), subtitle: "")
        }
        return [
            VadoGramListSection([.logo]),
            VadoGramListSection([
                .storyPrivacy(title: vgStoryViewTitle(locale),
                              detail: ru ? "Ответы и реакции видны автору" : "Authors can see replies and reactions",
                              enabled: SGSimpleSettings.shared.isStealthModeEnabled),
                row("ghost", "vg.ghost", "VGram.P.Ghost"),
                row("privacy", "hand.raised.fill", "VGram.P.Privacy"),
                row("security", "lock.shield.fill", "VGram.P.Security"),
                .richLink(id: "hiddenChats", icon: "lock.fill", title: ru ? "Скрытые чаты" : "Hidden chats", subtitle: "")
            ]),
            VadoGramListSection([
                .header(ru ? "Внешний вид" : "Appearance"),
                .richLink(id: "themes", icon: "paintpalette.fill", title: ru ? "Темы VGRAM" : "VGRAM themes", subtitle: ""),
                row("appearance", "slider.horizontal.3", "VGram.P.Appearance"),
                row("profile", "person.crop.circle.fill", "VGram.P.Profile"),
                row("chatList", "list.bullet.rectangle.fill", "VGram.P.ChatList"),
                row("tabBar", "rectangle.bottomthird.inset.filled", "VGram.P.TabBar")
            ]),
            VadoGramListSection([
                .header(ru ? "Чаты" : "Chats"),
                row("messages", "bubble.left.and.bubble.right.fill", "VGram.P.Messages"),
                row("bookmarks", "bookmark.fill", "VGram.Bookmarks"),
                row("activity", "clock.arrow.circlepath", "VGram.Activity"),
                row("ninja", "archivebox.fill", "VGram.P.Ninja")
            ]),
            VadoGramListSection([
                .header(ru ? "Инструменты" : "Tools"),
                row("calls", "phone.fill", "VGram.P.Calls"),
                row("network", "globe", "VGram.P.Network"),
                row("ai", "sparkles", "VGram.P.AI"),
                .richLink(id: "spotify", icon: "music.note", title: "Spotify", subtitle: ""),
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
        case "themes":
            vgPresentThemePicker(context: context)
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
    }, toggle: { id, enabled in
        if id == "storyPrivacy" {
            SGSimpleSettings.shared.storyStealthMode = enabled
            vadoGramNotifySettingsChanged()
        }
    }, search: { controller in
        // MARK: VGRAM — the magnifier at the top right opens the settings search too (item 186)
        (controller?.navigationController as? NavigationController)?.pushViewController(vgSettingsSearchController(context: context))
    })
}
