import Foundation
import UIKit
import SGSimpleSettings

// MARK: VGRAM — Leadgram-style menu: every row gets a small rounded coloured square with a symbol that fits its
// meaning, picked from the words of its title. Images are cached; turning the option off brings plain rows back.
private var vgRowIconCache: [String: UIImage] = [:]

// MARK: VGRAM — item 147: more rules and no grey squares. Colours follow the meaning (like iOS Settings); a title
// that no rule knows gets its own steady colour and symbol from its words, so neighbours rarely look the same.
private let vgRowIconRules: [([String], String, UInt32)] = [
    (["сброс", "reset"], "arrow.counterclockwise", 0xff3b30),
    (["сервис перевода", "translation service"], "globe", 0x007aff),
    (["сервис расшифровки", "transcription service"], "waveform.and.mic", 0xff9500),
    (["удалять и у", "delete for both"], "trash.slash.fill", 0xff3b30),
    (["скриншот", "screenshot", "записи экрана", "screen record"], "camera.viewfinder", 0x5856d6),
    (["ограничен", "restriction"], "lock.open.fill", 0x007aff),
    (["удал", "delet", "корзин", "журнал"], "trash.fill", 0xff3b30),
    (["измен", "edit", "правк"], "pencil", 0xff9500),
    (["призрак", "ghost", "невидим"], "vg.ghost", 0x5e5ce6), // MARK: VGram — item 257: a ghost
    (["просмотр историй", "story views", "тайный", "stealth"], "eye.slash.fill", 0x6156cb),
    (["стример", "streamer"], "dot.radiowaves.left.and.right", 0xff2d55),
    (["прочит", "read"], "checkmark.circle.fill", 0x007aff),
    (["печат", "typing", "набор"], "keyboard.fill", 0x5856d6),
    (["онлайн", "online", "в сети"], "circle.fill", 0x34c759),
    (["отсчёт", "countdown"], "timer", 0xff9500),
    (["кружк", "кружок", "round"], "video.circle.fill", 0xaf52de),
    (["голос", "voice", "микрофон", "mic"], "mic.fill", 0xff9500),
    (["прослушив", "listening"], "headphones", 0xff2d55),
    (["звон", "call"], "phone.fill", 0x34c759),
    (["fps", "кадр", "frame"], "speedometer", 0xff3b30),
    (["камер", "camera"], "camera.fill", 0x5856d6),
    (["качеств", "quality"], "4k.tv.fill", 0x30b0c7),
    (["плеер", "player"], "play.rectangle.fill", 0xff2d55),
    (["видео", "video"], "film.fill", 0x5ac8fa),
    (["фото", "photo", "галере", "gallery"], "photo.fill", 0x007aff),
    (["стикер", "sticker", "эмодзи", "emoji"], "face.smiling.fill", 0xffcc00),
    (["подар", "gift"], "gift.fill", 0xff2d55),
    (["звёзд", "звезд", "star", "premium", "трат", "spend"], "star.fill", 0xff9f0a),
    (["реакц", "reaction"], "heart.fill", 0xff2d55),
    (["уведом", "notif", "пуш"], "bell.fill", 0xff3b30),
    (["тема", "темы", "тему", "theme", "градиент", "gradient"], "paintpalette.fill", 0xaf52de),
    (["цвет", "colo"], "paintbrush.fill", 0xff2d55),
    (["шрифт", "font"], "textformat", 0x5856d6),
    (["перевод", "расшифров", "translat", "transcri"], "character.bubble.fill", 0x007aff),
    (["текст", "text"], "text.alignleft", 0x5856d6),
    (["пузыр", "bubble", "хвост", "tail"], "bubble.left.fill", 0x30b0c7),
    (["аватар", "avatar"], "person.crop.circle.fill", 0xff9500),
    (["сведени", "details", "сеанс", "session"], "info.circle.fill", 0x007aff),
    (["конфиденц", "privacy"], "hand.raised.fill", 0x007aff),
    (["профил", "profile", "контакт", "contact"], "person.fill", 0x34c759),
    (["истори", "stor"], "circle.dashed", 0xff9500),
    (["папк", "folder", "архив", "archive"], "folder.fill", 0x007aff),
    (["комментар", "comment", "обсуд"], "text.bubble.fill", 0x34c759),
    (["канал", "channel", "пост", "post"], "megaphone.fill", 0x007aff),
    (["мини-прил", "mini app", "javascript"], "app.badge.fill", 0xff9500),
    ([" бот", "боты", " bot", "bot "], "cpu", 0x5856d6),
    (["ссылк", "link"], "link", 0x30b0c7),
    (["парол", "password", "защит", "security", "блокир", "lock", "обман", "scam"], "lock.shield.fill", 0x007aff),
    (["реклам", " ad", "ads", "метк", "label"], "tag.fill", 0xff9500),
    (["счётчик", "счетчик", "counter", "просмотр", "view"], "number.circle.fill", 0x5856d6),
    (["свайп", "swipe"], "hand.draw.fill", 0x30b0c7),
    (["касан", "tap", "двойн", "тройн", "double", "triple"], "hand.tap.fill", 0xff9500),
    (["меню", "menu", "пункт"], "list.bullet.rectangle.fill", 0xaf52de),
    (["вкладк", "tab"], "rectangle.split.3x1.fill", 0xff2d55),
    (["значк", "badge", "статус", "status"], "app.badge.fill", 0xff3b30),
    (["скорост", "speed", "загруз", "скачив", "download", "upload"], "bolt.fill", 0xffcc00),
    (["служебн", "service", "подтвержд", "confirm", "вступ", "join"], "checkmark.seal.fill", 0x34c759),
    (["закреп", "pin"], "pin.fill", 0xff9500),
    (["отображен", "display", "вид ", "view", "широк", "wide"], "rectangle.on.rectangle", 0x5ac8fa),
    (["скры", "hide", "hidden"], "eye.slash.fill", 0x30b0c7),
    (["эффект", "effect", "снег", "snow", "свечен", "glow", "анимац", "живост", "motion"], "sparkles", 0xff9500),
    (["заметк", "note"], "note.text", 0xffcc00),
    (["закладк", "bookmark"], "bookmark.fill", 0xff9500),
    (["лент", "feed"], "newspaper.fill", 0xff9500),
    (["перес", "forward"], "arrowshape.turn.up.right.fill", 0x007aff),
    (["сохран", "save", "резерв", "backup"], "square.and.arrow.down.fill", 0x34c759),
    (["экспорт", "export", "поделит", "share"], "square.and.arrow.up.fill", 0x007aff),
    (["запис", "record"], "record.circle.fill", 0xff3b30),
    (["поиск", "search", "хэштег", "hashtag"], "magnifyingglass", 0x5856d6),
    (["звук", "sound", "громк", "audio", "музык", "music", "песн", "song"], "music.note", 0xff2d55),
    (["сообщен", "message", "чат", "chat", "ответ", "reply"], "message.fill", 0x34c759),
    (["сеть", "сети", "network", "прокси", "proxy", "vless"], "network", 0x30b0c7),
    ([" ии ", " ai ", "ассистент", "assistant", "плагин", "plugin"], "wand.and.stars", 0x5856d6),
    (["обновлен", "update", "что нового", "what's new"], "arrow.triangle.2.circlepath", 0x34c759),
    (["язык", "language", "globe"], "globe", 0x007aff),
    (["время", "time", "секунд", "дата", "date"], "clock.fill", 0xff9500),
    (["размер", "size", "масштаб"], "textformat.size", 0x5856d6),
    (["вибрац", "haptic", "отдач", "встряск", "shake"], "iphone.radiowaves.left.and.right", 0xaf52de),
    (["экран", "screen", "настрой", "settings"], "iphone", 0x5ac8fa),
    (["dynamic island", "остров"], "capsule.fill", 0x1c1c1e)
]

// For titles no rule knows: a steady pick from these, by the title's words.
private let vgFallbackSymbols: [String] = ["star.fill", "bolt.fill", "slider.horizontal.3", "wand.and.stars", "square.grid.2x2.fill", "hand.tap.fill", "switch.2", "flag.fill", "leaf.fill", "flame.fill", "drop.fill", "puzzlepiece.fill"]
private let vgFallbackColors: [UInt32] = [0xff9500, 0x34c759, 0x007aff, 0xaf52de, 0xff2d55, 0x30b0c7, 0x5856d6, 0xffcc00, 0xff3b30, 0x5ac8fa]

public func vgRowIconsEnabled() -> Bool {
    return (UserDefaults.standard.object(forKey: "vadogram.rowIcons") as? Bool) ?? true
}

func vgRowIconStyle(for title: String) -> (symbol: String, color: UInt32) {
    let lower = " " + title.lowercased() + " "
    // A steady number from the title (not Swift's hashValue, which changes between launches)
    var seed: UInt32 = 5381
    for scalar in title.lowercased().unicodeScalars {
        seed = (seed &* 33) &+ scalar.value
    }
    var symbol = vgFallbackSymbols[Int(seed % UInt32(vgFallbackSymbols.count))]
    var color: UInt32 = vgFallbackColors[Int((seed / 7) % UInt32(vgFallbackColors.count))]
    for (words, ruleSymbol, ruleColor) in vgRowIconRules {
        if words.contains(where: { lower.contains($0) }) {
            symbol = ruleSymbol
            color = ruleColor
            break
        }
    }
    // MARK: VGRAM — the rows of one group share its colour (item 165): the colour follows the group
    if let groupColor = vgRowIconColorOverrides[title.lowercased()] {
        color = groupColor
    }
    return (symbol, color)
}

/// Group colours set by the settings screen: lowercased row title → colour of the group the row belongs to.
public var vgRowIconColorOverrides: [String: UInt32] = [:]

/// The colour a row's icon gets from its own rules (and its group, if one was set).
public func vgRowIconColor(for title: String) -> UInt32 {
    return vgRowIconStyle(for: title).color
}

// MARK: VGRAM — the place of a row's colour in the list: red first, then pink, orange, yellow, green, teal, blue,
// indigo, purple. Rows of one colour stand together, so colours don't jump around a screen (item 158).
public func vgRowIconColorRank(for title: String) -> Int {
    switch vgRowIconStyle(for: title).color {
    case 0xff3b30: return 0
    case 0xff2d55: return 1
    case 0xff9500, 0xff9f0a: return 2
    case 0xffcc00: return 3
    case 0x34c759: return 4
    case 0x30b0c7, 0x5ac8fa: return 5
    case 0x007aff: return 6
    case 0x5856d6, 0x5e5ce6: return 7
    case 0xaf52de: return 8
    default: return 9
    }
}

public func vgRowIcon(for title: String, dark: Bool = false) -> UIImage? {
    guard vgRowIconsEnabled() else { return nil }
    let symbol = vgRowIconStyle(for: title).symbol.replacingOccurrences(of: ".fill", with: "")
    let color = UIColor(white: dark ? 0.92 : 0.17, alpha: 1)
    let config = UIImage.SymbolConfiguration(pointSize: 20, weight: .regular)
    let image = symbol == "vg.ghost" ? vgGhostGlyph(side: 24, color: color, filled: false) :
        (UIImage(systemName: symbol, withConfiguration: config) ?? UIImage(systemName: "slider.horizontal.3", withConfiguration: config))
    guard let image else { return nil }
    return UIGraphicsImageRenderer(size: CGSize(width: 30, height: 30)).image { _ in
        let scale = min(1, 26 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        image.withTintColor(color, renderingMode: .alwaysOriginal).draw(in: CGRect(x: (30 - size.width) / 2, y: (30 - size.height) / 2, width: size.width, height: size.height))
    }
}

public func vgSettingsIcon(symbol: String, color: UInt32) -> UIImage? {
    let key = "\(symbol)-\(color)"
    if let cached = vgRowIconCache[key] {
        return cached
    }
    let side: CGFloat = 30.0
    let configuration = UIImage.SymbolConfiguration(pointSize: 15.0, weight: .semibold)
    let glyph: UIImage?
    if symbol == "vg.ghost" {
        glyph = vgGhostGlyph(side: 21.0, color: .white, filled: true)
    } else {
        glyph = UIImage(systemName: symbol, withConfiguration: configuration) ?? UIImage(systemName: "gearshape.fill", withConfiguration: configuration)
    }
    let background = UIColor(red: CGFloat((color >> 16) & 0xff) / 255.0, green: CGFloat((color >> 8) & 0xff) / 255.0, blue: CGFloat(color & 0xff) / 255.0, alpha: 1.0)
    let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { renderer in
        let rect = CGRect(x: 0.0, y: 0.0, width: side, height: side)
        UIBezierPath(roundedRect: rect, cornerRadius: 8.5).addClip()
        background.setFill()
        renderer.fill(rect)
        let shades = [UIColor(white: 1.0, alpha: 0.16).cgColor, UIColor(white: 0.0, alpha: 0.14).cgColor]
        if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: shades as CFArray, locations: nil) {
            renderer.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 5.0, y: side), options: [.drawsAfterEndLocation])
        }
        if let glyph {
            let size = glyph.size
            let scale = min(1.0, (side - 10.0) / max(size.width, size.height))
            let drawSize = CGSize(width: size.width * scale, height: size.height * scale)
            glyph.withTintColor(.white, renderingMode: .alwaysOriginal).draw(in: CGRect(x: (side - drawSize.width) / 2.0, y: (side - drawSize.height) / 2.0, width: drawSize.width, height: drawSize.height))
        }
    }
    vgRowIconCache[key] = image
    return image
}
