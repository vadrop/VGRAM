import Foundation
import UIKit
import Display
import AccountContext
import SGSimpleSettings
import SGItemListUI

func ayuUIFont(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont {
    UIFont.systemFont(ofSize: size, weight: weight)
}

enum AyuGramRowColor {
    static let red = UIColor.systemRed, green = UIColor.systemGreen, blue = UIColor.systemBlue
    static let indigo = UIColor.systemIndigo, purple = UIColor.systemPurple, teal = UIColor.systemTeal
    static let gray = UIColor.systemGray, pink = UIColor.systemPink, orange = UIColor.systemOrange
}

func ayuGramRowIcon(_ symbol: String, color: UIColor) -> UIImage? {
    vgSettingsIcon(symbol: symbol, color: VGQuartz.enabled ? VGQuartz.color & 0x00ffffff : 0x56565c)
}

func vgMoreFeatures(context: AccountContext, favoriteFocus: String? = nil) -> ViewController {
    return vadoGramListController(context: context, title: { $0.hasPrefix("ru") ? "Дополнительные функции" : "More features" }, favoriteScope: "extras", favoriteFocus: favoriteFocus, sections: vgExtrasSections, tap: { id, controller in
        vgExtrasTap(id, context: context, controller: controller)
    }, toggle: { id, enabled in
        if id == "neon" {
            AyuGramSettings.shared.set("staticQuartz", !enabled)
            VGQuartz.refresh()
        } else {
            AyuGramSettings.shared.set(id, enabled)
        }
        vadoGramNotifySettingsChanged()
    })
}

func vgExtrasSections(_ locale: String) -> [VadoGramListSection] {
        let ru = locale.hasPrefix("ru")
        let settings = AyuGramSettings.shared
        func toggle(_ key: String, _ russian: String, _ english: String) -> VadoGramListRow {
            .toggle(id: key, title: ru ? russian : english, value: settings.value(key))
        }
        let chat = VadoGramListSection([
            .header(ru ? "Чаты и профиль" : "Chats and profile"),
            .iconLink(id: "voice", icon: "waveform", title: ru ? "Эффекты голоса" : "Voice effects", label: ""),
            .iconLink(id: "rules", icon: "bell.badge", title: ru ? "Правила уведомлений" : "Notification rules", label: ""),
            .iconLink(id: "bio", icon: "music.note", title: ru ? "Музыка в описании профиля" : "Now playing in bio", label: ""),
            .iconLink(id: "location", icon: "mappin.and.ellipse", title: ru ? "Замена геопозиции" : "Location override", label: ""),
            .iconLink(id: "gifts", icon: "gift", title: ru ? "Локальные подарки для QR" : "Local QR gifts", label: ""),
            .iconLink(id: "profile", icon: "person.crop.circle", title: ru ? "Открыть профиль по ID" : "Open profile by ID", label: ""),
            .iconLink(id: "float", icon: "rectangle.on.rectangle", title: ru ? "Плавающие окна" : "Floating windows", label: "")
        ])
        let privacy = VadoGramListSection([
            .header(ru ? "Отправка" : "Sending"),
            toggle("stripMediaMetadata", "Убирать метаданные фото", "Remove photo metadata"),
            toggle("randomFileNames", "Случайные имена файлов", "Randomize file names"),
            toggle("cleanTrackingLinks", "Убирать метки отслеживания из ссылок", "Remove tracking parameters"),
            toggle("linkedPostMedia", "Показывать медиа из постов по ссылке", "Show media from linked posts"),
            toggle("virtualKeyboard", "Встроенная клавиатура", "Built-in keyboard"),
            toggle("translateInputButton", "Перевод в поле ввода", "Translate in composer"),
            .footer(ru ? "Удерживай глобус для выбора языка. Перевод черновика использует сервис Telegram." : "Hold the globe to choose a language. Draft translation uses Telegram.")
        ])
        let player = VadoGramListSection([
            .header(ru ? "Воспроизведение" : "Playback"),
            toggle("noVoiceAutoplay", "Не включать следующее голосовое", "Stop after each voice message"),
            toggle("rememberPlaybackSpeed", "Запоминать скорость музыки", "Remember music speed"),
            toggle("playerKeepScreenOn", "Не гасить экран в плеере", "Keep screen on in player")
        ])
        let look = VadoGramListSection([
            .header(ru ? "Интерфейс" : "Interface"),
            .iconLink(id: "gradient", icon: "paintpalette", title: ru ? "Градиент списка чатов" : "Chat list gradient", label: ""),
            toggle("profileBlur", "Размытый фон из аватара", "Blur avatar into header"),
            .toggle(id: "neon", title: ru ? "Неоновые переливы кристалла" : "Animated crystal glow", value: !settings.value("staticQuartz")),
            toggle("blurAppSwitcher", "Размытие в переключателе приложений", "Blur app switcher"),
            toggle("disableHaptics", "Выключить виброотклик", "Disable haptics"),
            toggle("accentPerAccount", "Свой акцент для каждого аккаунта", "Accent per account"),
            toggle("hidePaidReactionGlow", "Скрыть свечение платных реакций", "Hide paid reaction glow")
        ])
        let bearing = UserDefaults.standard.object(forKey: "vadogram.particleBearing") as? NSNumber
        return [chat, privacy, player, look, VadoGramListSection([.direction("vadogram.particleBearing", bearing?.doubleValue, nil, nil)])]
}

func vgExtrasTap(_ id: String, context: AccountContext, controller: ViewController?) {
        let push: (ViewController) -> Void = { [weak controller] next in
            (controller?.navigationController as? NavigationController)?.pushViewController(next)
        }
        switch id {
        case "voice": push(ayuGramVoiceEffectsController(context: context))
        case "rules": push(ayuGramNotificationRulesController(context: context))
        case "bio": push(ayuGramBioNowPlayingController(context: context))
        case "float": push(ayuGramFloatingSettingsController(context: context))
        case "location": push(ayuGramFakeLocationController(context: context))
        case "gradient": push(vgGradientSettings(context: context))
        case "gifts": push(ayuGramFakeGiftsController(context: context))
        case "profile": ayuGramOpenByIdPrompt(context: context, push: push, present: { [weak controller] next in
            controller?.present(next, in: .window(.root))
        })
        default: break
        }
}
