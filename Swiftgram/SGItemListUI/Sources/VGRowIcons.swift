import Foundation
import UIKit

// MARK: VGRAM — Leadgram-style menu: every row gets a small rounded coloured square with a symbol that fits its
// meaning, picked from the words of its title. Images are cached; turning the option off brings plain rows back.
private var vgRowIconCache: [String: UIImage] = [:]

private let vgRowIconRules: [([String], String, UInt32)] = [
    (["удал", "delet", "корзин", "журнал"], "trash.fill", 0xff3b30),
    (["измен", "edit", "правк"], "pencil", 0xff9500),
    (["призрак", "ghost", "невидим", "stealth"], "eye.slash.fill", 0x8e8e93),
    (["прочит", "read"], "checkmark.circle.fill", 0x007aff),
    (["печат", "typing", "набор"], "keyboard.fill", 0x5856d6),
    (["онлайн", "online", "в сети"], "circle.fill", 0x34c759),
    (["кружк", "кружок", "round"], "video.circle.fill", 0xaf52de),
    (["голос", "voice", "микрофон", "mic"], "mic.fill", 0xff9500),
    (["звон", "call"], "phone.fill", 0x34c759),
    (["камер", "camera", "fps", "кадр"], "camera.fill", 0x636366),
    (["видео", "video"], "film.fill", 0x5ac8fa),
    (["фото", "photo", "галере", "gallery"], "photo.fill", 0x007aff),
    (["стикер", "sticker", "эмодзи", "emoji"], "face.smiling.fill", 0xffcc00),
    (["реакц", "reaction"], "heart.fill", 0xff2d55),
    (["уведом", "notif", "пуш"], "bell.fill", 0xff3b30),
    (["тема", "темы", "тему", "theme", "градиент", "gradient"], "paintpalette.fill", 0xaf52de),
    (["цвет", "colo"], "paintbrush.fill", 0xff2d55),
    (["шрифт", "font", "текст", "text"], "textformat", 0x5856d6),
    (["пузыр", "bubble", "хвост", "tail"], "bubble.left.fill", 0x30b0c7),
    (["аватар", "avatar"], "person.crop.circle.fill", 0xff9500),
    (["профил", "profile"], "person.fill", 0x007aff),
    (["истори", "stor"], "circle.dashed", 0xff9500),
    (["папк", "folder"], "folder.fill", 0x007aff),
    (["канал", "channel"], "megaphone.fill", 0x007aff),
    ([" бот", "боты", " bot"], "cpu", 0x5856d6),
    (["ссылк", "link"], "link", 0x30b0c7),
    (["парол", "password", "защит", "security", "блокир", "lock"], "lock.fill", 0x8e8e93),
    (["скры", "hide", "hidden"], "eye.slash.fill", 0x636366),
    (["эффект", "effect", "снег", "snow", "свечен", "glow", "анимац"], "sparkles", 0xff9500),
    (["заметк", "note"], "note.text", 0xffcc00),
    (["лент", "feed"], "newspaper.fill", 0xff9500),
    (["перес", "forward"], "arrowshape.turn.up.right.fill", 0x007aff),
    (["сохран", "save", "резерв", "backup"], "square.and.arrow.down.fill", 0x34c759),
    (["экспорт", "export", "поделит", "share"], "square.and.arrow.up.fill", 0x007aff),
    (["запис", "record"], "record.circle.fill", 0xff3b30),
    (["поиск", "search"], "magnifyingglass", 0x8e8e93),
    (["звук", "sound", "громк", "audio", "музык", "music"], "speaker.wave.2.fill", 0xff2d55),
    (["сообщен", "message", "чат", "chat"], "message.fill", 0x34c759),
    (["сеть", "сети", "network", "прокси", "proxy", "vless"], "network", 0x30b0c7),
    ([" ии ", " ai ", "ассистент", "assistant"], "sparkles", 0x5856d6),
    (["обновлен", "update"], "arrow.triangle.2.circlepath", 0x34c759),
    (["язык", "language", "перев", "translat"], "globe", 0x007aff),
    (["время", "time", "секунд", "дата", "date"], "clock.fill", 0xff9500),
    (["размер", "size", "масштаб"], "textformat.size", 0x5856d6),
    (["вибрац", "haptic", "отдач"], "iphone.radiowaves.left.and.right", 0xaf52de)
]

public func vgRowIconsEnabled() -> Bool {
    return (UserDefaults.standard.object(forKey: "vadogram.rowIcons") as? Bool) ?? true
}

public func vgRowIcon(for title: String) -> UIImage? {
    guard vgRowIconsEnabled() else {
        return nil
    }
    let lower = " " + title.lowercased() + " "
    var symbol = "gearshape.fill"
    var color: UInt32 = 0x8e8e93
    for (words, ruleSymbol, ruleColor) in vgRowIconRules {
        if words.contains(where: { lower.contains($0) }) {
            symbol = ruleSymbol
            color = ruleColor
            break
        }
    }
    let key = "\(symbol)-\(color)"
    if let cached = vgRowIconCache[key] {
        return cached
    }
    let side: CGFloat = 29.0
    let configuration = UIImage.SymbolConfiguration(pointSize: 15.0, weight: .semibold)
    let glyph = UIImage(systemName: symbol, withConfiguration: configuration) ?? UIImage(systemName: "gearshape.fill", withConfiguration: configuration)
    let background = UIColor(red: CGFloat((color >> 16) & 0xff) / 255.0, green: CGFloat((color >> 8) & 0xff) / 255.0, blue: CGFloat(color & 0xff) / 255.0, alpha: 1.0)
    let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
        let rect = CGRect(x: 0.0, y: 0.0, width: side, height: side)
        background.setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: 7.0).fill()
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
