import Foundation
import AccountContext
import Display
import TelegramPresentationData

private enum VGGradient {
    static let key = "vadogram.gradient."
    static let defaults = UserDefaults.standard
    static let presets = [["705fff","11c9d0","347cff"], ["fe6887","a266fc","5c3cb6"], ["343434","d1d1d1","686868"]]
    static var colors: [String] {
        let saved = (defaults.stringArray(forKey: key + "colors") ?? []).filter { $0.count == 6 && UInt32($0, radix: 16) != nil }
        return saved.count < 2 ? presets[0] : Array(saved.prefix(6))
    }
    static var custom: [[String: Any]] {
        return defaults.array(forKey: key + "custom") as? [[String: Any]] ?? []
    }
    static func change(_ name: String, _ value: Any) {
        defaults.set(value, forKey: key + name)
        NotificationCenter.default.post(name: Notification.Name("VGRAM.listGradient"), object: nil)
        vadoGramNotifySettingsChanged()
    }
    static func choice(_ name: String) -> Int {
        min(2, max(0, defaults.integer(forKey: key + name)))
    }
}

func vgGradientSettings(context: AccountContext, favoriteFocus: String? = nil) -> ViewController {
    typealias G = VGGradient
    return vadoGramListController(context: context, title: { $0.hasPrefix("ru") ? "Градиент списка чатов" : "Chat list gradient" }, favoriteScope: "gradient", favoriteFocus: favoriteFocus, sections: { language in
        let ru = language.hasPrefix("ru")
        let styles = ru ? ["Линейный","Радиальный","Круговой"] : ["Linear","Radial","Conic"]
        let speeds = ru ? ["Медленно","Обычно","Быстро"] : ["Slow","Medium","Fast"]
        let angle = (G.defaults.object(forKey: G.key + "angle") as? NSNumber)?.doubleValue ?? 135
        let controls = VadoGramListSection([
            .toggle(id: "enabled", title: ru ? "Включить градиент" : "Enable gradient", value: G.defaults.bool(forKey: G.key + "enabled")),
            .link(id: "style", title: ru ? "Стиль" : "Style", label: styles[G.choice("style")]),
            .toggle(id: "animation", title: ru ? "Переливы" : "Animate", value: G.defaults.bool(forKey: G.key + "animation")),
            .link(id: "speed", title: ru ? "Скорость" : "Speed", label: speeds[G.choice("speed")])
        ])
        var rows: [VadoGramListRow] = [.header(ru ? "Цвета" : "Colors")]
        for (index, color) in G.colors.enumerated() {
            rows.append(.link(id: "color/\(index)", title: (ru ? "Цвет " : "Color ") + String(index + 1), label: "#" + color.uppercased()))
        }
        if G.colors.count < 6 { rows.append(.link(id: "add", title: ru ? "Добавить цвет" : "Add color", label: "")) }
        if G.colors.count > 2 { rows.append(.link(id: "remove", title: ru ? "Удалить последний цвет" : "Remove last color", label: "")) }
        var result = [controls, VadoGramListSection(rows)]
        if G.choice("style") != 1 {
            result.append(VadoGramListSection([.direction(G.key + "angle", angle, ru ? "Угол градиента" : "Gradient angle", ru ? "Поверни стрелку" : "Drag the arrow")]))
        }
        let names = ru ? ["Северное сияние", "Аметист", "Серебро"] : ["Aurora", "Amethyst", "Silver"]
        var saved: [VadoGramListRow] = [.header(ru ? "Наборы" : "Presets")]
        for (i, title) in names.enumerated() { saved.append(.link(id: "apply/\(i)", title: title, label: "")) }
        for i in G.custom.indices {
            saved.append(.link(id: "saved/\(i)", title: (ru ? "Мой градиент " : "My gradient ") + String(i + 1), label: ""))
        }
        saved.append(.link(id: "save", title: ru ? "Сохранить градиент" : "Save gradient", label: ""))
        result.append(VadoGramListSection(saved))
        return result
    }, tap: { id, _ in
        let parts = id.split(separator: "/")
        let index = parts.count == 2 ? Int(parts[1]) ?? -1 : -1
        switch String(parts[0]) {
        case "color", "add":
            let colors = G.colors
            VGColorPickerHelper.present(initialHex: colors.indices.contains(index) ? colors[index] : nil) { hex in
                var changed = colors
                if changed.indices.contains(index) { changed[index] = hex } else if changed.count < 6 { changed.append(hex) }
                G.change("colors", changed)
            }
        case "remove": G.change("colors", Array(G.colors.dropLast()))
        case "style", "speed": G.change(id, (G.choice(id) + 1) % 3)
        case "save":
            var saved = G.custom
            let angle = G.defaults.object(forKey: G.key + "angle") as? NSNumber ?? 135
            saved.append(["colors": G.colors, "angle": angle, "speed": G.choice("speed"), "style": G.choice("style"), "animation": G.defaults.bool(forKey: G.key + "animation")])
            G.change("custom", saved)
        case "apply":
            guard G.presets.indices.contains(index) else { return }
            G.defaults.set(G.presets[index], forKey: G.key + "colors")
            G.change("enabled", true)
        case "saved":
            guard G.custom.indices.contains(index) else { return }
            let values = G.custom[index]
            for name in ["colors", "angle", "speed", "style", "animation"] { G.defaults.set(values[name], forKey: G.key + name) }
            G.change("enabled", true)
        default: break
        }
    }, toggle: { id, on in G.change(id, on) })
}
