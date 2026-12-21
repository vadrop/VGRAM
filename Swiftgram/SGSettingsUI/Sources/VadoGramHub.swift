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

private func vadoGramHubListController(context: AccountContext, favoriteFocus: String? = nil) -> ViewController {
    return vadoGramListController(context: context, title: { _ in
        return "VGRAM · " + (Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—")
    }, favoriteScope: "hub", favoriteFocus: favoriteFocus, sections: vgHubSections, tap: { id, controller in
        vgHubTap(id, context: context, controller: controller)
    }, toggle: { _, _ in
    })
}

func vgHubSections(_ locale: String) -> [VadoGramListSection] {
        let ru = locale.hasPrefix("ru")
        let row: (String, String, String) -> VadoGramListRow = { id, icon, titleKey in
            return .richLink(id: id, icon: icon, title: i18n(titleKey, locale), subtitle: "")
        }
        let current = VGMaterial.current
        let active = ru ? "Выбрано" : "Active"
        var result = [VadoGramListSection([.logo]), VadoGramListSection([
            .header(ru ? "Оформление интерфейса" : "Interface style"),
            .iconLink(id: "vgram.material.off", icon: "circle.slash", title: ru ? "Выкл." : "Off", label: current == nil ? active : ""),
            .iconLink(id: "vgram.material.crystal", icon: "hexagon", title: ru ? "Кристалл" : "Crystal", label: current == .crystal ? active : ""),
            .iconLink(id: "vgram.material.aurora", icon: "waveform", title: ru ? "Северное сияние" : "Aurora Borealis", label: current == .aurora ? active : "")
        ]), VadoGramListSection([
            .richLink(id:"search",icon:"magnifyingglass",title:ru ? "Поиск настроек" : "Find a setting",subtitle:""),
            .richLink(id:"favorites",icon:"star.fill",title:ru ? "Избранное" : "Favorites",subtitle:"")
        ])]
        result.append(VadoGramListSection([
            .richLink(id:"ghost",icon:"vg.ghost",title:i18n("VGram.P.Ghost",locale),subtitle:ru ? "Просмотры историй и отметки прочтения" : "Story views and read receipts"),
            .richLink(id:"themes",icon:"swatchpalette",title:ru ? "Темы и стекло" : "Themes & glass",subtitle:ru ? "Палитра · Прозрачность · Размытие" : "Palette · Transparency · Blur"),
            .richLink(id:"icons",icon:"app.dashed",title:ru ? "Иконка приложения" : "App icon",subtitle:ru ? "Кварцевый самолётик и 7 призраков" : "Quartz plane and 7 ghosts")
        ]))
        result += [
            VadoGramListSection([
                .header(locale.hasPrefix("ru") ? "Чаты" : "Chats"),
                row("ninja", "clock.arrow.circlepath", "VGram.P.Ninja"),
                .richLink(id: "extras", icon: "slider.horizontal.3", title: ru ? "Дополнительные функции" : "More features", subtitle: ""),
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
                .richLink(id: "studio", icon: "slider.horizontal.3", title: ru ? "Жесты, расписание и профили" : "Gestures, schedule & profiles", subtitle: ""),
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
        return result
}

func vgHubTap(_ id: String, context: AccountContext, controller: ViewController?) {
        let navigationController = controller?.navigationController as? NavigationController
        let openTelegram: (String) -> Void = { url in
            context.sharedContext.openExternalUrl(context: context, urlContext: .generic, url: url, forceExternal: false, presentationData: context.sharedContext.currentPresentationData.with { $0 }, navigationController: navigationController, dismissInput: {})
        }
        if id == "vgram.material.off" || VGMaterial(rawValue: id) != nil {
            vgApplyMaterial(VGMaterial(rawValue: id))
            return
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
            openTelegram("https://t.me/VGRAM_iOS")
        case "chat":
            openTelegram("https://t.me/VGRAM_iOS?direct")
        case "contact":
            openTelegram("https://t.me/vadr0p")
        default:
            break
        }
}
