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
import PresentationDataUtils

// MARK: VGRAM — every open VGRAM menu, so a shake can tell that you are inside the mod and close it
let vgOpenHubControllers = NSHashTable<ViewController>.weakObjects()

func vadoGramHubController(context: AccountContext) -> ViewController {
    let controller = vadoGramHubListController(context: context)
    vgOpenHubControllers.add(controller)
    // Compare mod preferences on exit. Background writes and the live story switch
    // should not prompt for a restart, and a dismissed controller needs no observers.
    if let listController = controller as? ItemListController {
        let original = vgRestartPreferences()
        let previousAppear = listController.didAppear
        listController.didAppear = { [weak listController] firstTime in
            previousAppear?(firstTime)
            guard firstTime, let listController, listController.viewIfLoaded?.window != nil else { return }
            let key = "vg.channelNews.inviteShown.\(context.account.id.int64)"
            guard !UserDefaults.standard.bool(forKey: key) else { return }
            UserDefaults.standard.set(true, forKey: key)
            let data = context.sharedContext.currentPresentationData.with { $0 }
            let ru = data.strings.baseLanguageCode.hasPrefix("ru")
            let alert = textAlertController(context: context, title: ru ? "Новости VGRAM" : "VGRAM news", text: ru ? "Все новости и сборки публикуются в официальном канале @VGRAM_iOS. Открыть его? Подписка добровольная." : "News and new builds are posted in the official @VGRAM_iOS channel. Open it? Joining is optional.", actions: [
                TextAlertAction(type: .genericAction, title: ru ? "Не сейчас" : "Not now", action: {}),
                TextAlertAction(type: .defaultAction, title: ru ? "Открыть канал" : "Open channel", action: { [weak listController] in
                    vgHubTap("channel", context: context, controller: listController)
                })
            ])
            listController.present(alert, in: .window(.root))
        }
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
    let liveKeys: Set<String> = [SGSimpleSettings.Keys.storyStealthMode.rawValue,
                                 SGSimpleSettings.Keys.ghostReadReceipts.rawValue,
                                 SGSimpleSettings.Keys.ghostTyping.rawValue,
                                 SGSimpleSettings.Keys.ghostOnlineStatus.rawValue, "vadogram.updateCheck"]
    return UserDefaults.standard.dictionaryRepresentation().filter { key, value in
        if liveKeys.contains(key) {
            return false
        }
        return keys.contains(key) || (key.hasPrefix("vadogram.") && value is Bool)
    } as NSDictionary
}

func vgStoryViewTitle(_ locale: String) -> String {
    return locale.hasPrefix("ru") ? "Скрывать просмотр историй" : "Hide story views"
}

private func vadoGramHubListController(context: AccountContext, favoriteFocus: String? = nil) -> ViewController {
    return vadoGramListController(context: context, title: { _ in
        return "VGRAM"
    }, favoriteScope: "hub", favoriteFocus: favoriteFocus, sections: vgHubSections, tap: { id, controller in
        vgHubTap(id, context: context, controller: controller)
    }, toggle: { _, _ in
    })
}

func vgHubSections(_ locale: String) -> [VadoGramListSection] {
        let ru = locale.hasPrefix("ru")
        let row: (String, String, String) -> VadoGramListRow = { id, icon, titleKey in
            let key = "VGram.Hub.Sub." + id
            let detail = i18n(key, locale)
            return .richLink(id: id, icon: icon, title: i18n(titleKey, locale), subtitle: detail == key ? "" : detail)
        }
        var result = [VadoGramListSection([.logo]), VadoGramListSection([
            .richLink(id:"search",icon:"magnifyingglass",title:ru ? "Поиск настроек" : "Find a setting",subtitle:"")
        ]), VadoGramListSection([
            .richLink(id:"favorites",icon:"star",title:ru ? "Избранное" : "Favorites",subtitle:"")
        ])]
        result += [
            VadoGramListSection(id: "chats", [
                .header(locale.hasPrefix("ru") ? "Чаты" : "Chats"),
                .richLink(id:"ghost",icon:"vg.ghost",title:i18n("VGram.P.Ghost",locale),subtitle:ru ? "Просмотры историй и отметки прочтения" : "Story views and read receipts"),
                .richLink(id:"themes",icon:"swatchpalette",title:ru ? "Темы" : "Themes",subtitle:ru ? "Светлая, тёмная, AMOLED и цвета чата" : "Light, dark, AMOLED and chat colors"),
                .richLink(id: "ninja", icon: "trash", title: ru ? "Удаления и правки" : "Deleted & edited", subtitle: ru ? "Сохранение сообщений и уведомления" : "Message history and notifications"),
                .richLink(id: "extras", icon: "slider.horizontal.3", title: ru ? "Дополнительные функции" : "More features", subtitle: ""),
                row("messages", "bubble.left.and.bubble.right", "VGram.P.Messages"),
                row("chatList", "list.bullet.rectangle", "VGram.P.ChatList"),
                row("activity", "clock.arrow.circlepath", "VGram.Activity"),
                row("bookmarks", "bookmark", "VGram.Bookmarks"),
                .richLink(id: "hiddenChats", icon: "eye.slash", title: locale.hasPrefix("ru") ? "Скрытые чаты" : "Hidden chats", subtitle: locale.hasPrefix("ru") ? "Чаты, спрятанные из списка, за Face ID" : "Chats hidden from the list, behind Face ID")
            ]),
            VadoGramListSection(id: "privacy", [
                .header(locale.hasPrefix("ru") ? "Приватность и защита" : "Privacy and protection"),
                row("privacy", "hand.raised", "VGram.P.Privacy"),
                row("security", "lock.shield", "VGram.P.Security")
            ]),
            VadoGramListSection(id: "network", [
                .header(locale.hasPrefix("ru") ? "Звонки и сеть" : "Calls and network"),
                row("calls", "phone", "VGram.P.Calls"),
                row("network", "globe", "VGram.P.Network")
            ]),
            VadoGramListSection(id: "look", [
                .header(locale.hasPrefix("ru") ? "Внешний вид" : "Look"),
                .richLink(id:"icons",icon:"app.dashed",title:ru ? "Иконка приложения" : "App icon",subtitle:ru ? "14 иконок: семь призраков на чёрном и белом фоне" : "14 icons: seven ghosts on black and white backgrounds"),
                row("appearance", "paintbrush", "VGram.P.Appearance"),
                row("profile", "person.crop.circle", "VGram.P.Profile"),
                row("tabBar", "square.bottomhalf.filled", "VGram.P.TabBar")
            ]),
            VadoGramListSection(id: "other", [
                .header(locale.hasPrefix("ru") ? "Прочее" : "Other"),
                row("ai", "sparkles", "VGram.P.AI"),
                .richLink(id: "spotify", icon: "music.note.list", title: "Spotify", subtitle: locale.hasPrefix("ru") ? "Что играет в Spotify, с текстом песни" : "What Spotify plays, with lyrics"),
                .richLink(id: "studio", icon: "slider.horizontal.3", title: ru ? "Жесты и профили" : "Gestures & profiles", subtitle: ""),
                row("backup", "arrow.up.arrow.down", "VGram.P.Backup")
            ]),
            VadoGramListSection(id: "vipn", [
                .header("ViPN"),
                .richLink(id: "vipnConnect", icon: "bolt", title: i18n("VadoGram.ViPN.Connect", locale), subtitle: i18n("VGram.Hub.Sub.vipnConnect", locale)),
                .richLink(id: "vipnTrial", icon: "gift", title: i18n("VadoGram.ViPN.Trial", locale), subtitle: i18n("VGram.Hub.Sub.vipnTrial", locale)),
                .richLink(id: "vipnChannel", icon: "megaphone", title: i18n("VadoGram.ViPN.Channel", locale), subtitle: i18n("VGram.Hub.Sub.vipnChannel", locale)),
                .footer(i18n("VadoGram.ViPN.Notice", locale))
            ]),
            VadoGramListSection(id: "links", [
                .header(i18n("VadoGram.Hub.Links", locale)),
                .richLink(id: "whatsNew", icon: "sparkles.rectangle.stack", title: i18n("VGram.WhatsNew.Button", locale), subtitle: ""),
                .richLink(id: "channel", icon: "megaphone", title: i18n("VadoGram.Hub.Channel", locale), subtitle: ru ? "Новости и сборки в канале @VGRAM_iOS" : "News and builds in @VGRAM_iOS"),
                .richLink(id: "chat", icon: "bubble.left", title: i18n("VadoGram.Hub.Chat", locale), subtitle: i18n("VGram.Hub.Sub.chat", locale)),
                .richLink(id: "contact", icon: "paperplane", title: i18n("VadoGram.ContactDeveloper", locale), subtitle: "@vadr0p"),
                .footer(i18n("VadoGram.About.Notice", locale))
            ])
        ]
        return result
}

func vgHubTap(_ id: String, context: AccountContext, controller: ViewController?) {
        let navigationController = controller?.navigationController as? NavigationController
        let openTelegram: (String) -> Void = { url in
            context.sharedContext.openExternalUrl(context: context, urlContext: .generic, url: url, forceExternal: false, presentationData: context.sharedContext.currentPresentationData.with { $0 }, navigationController: navigationController, dismissInput: {})
        }
        if id == "favorites" {
            navigationController?.pushViewController(vgSettingsSearchController(context: context, favorites: true))
            return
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
        case "extras":
            navigationController?.pushViewController(vgMoreFeatures(context: context))
        case "studio", "icons":
            vgPresentStudio(context: context, icons: id == "icons")
        case "themes":
            vgPresentThemePicker(context: context, source: controller)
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
            openTelegram(vgOfficialNewsChannelURL)
        case "chat":
            openTelegram("https://t.me/VGRAM_iOS?direct")
        case "contact":
            openTelegram("https://t.me/vadr0p")
        default:
            break
        }
}
