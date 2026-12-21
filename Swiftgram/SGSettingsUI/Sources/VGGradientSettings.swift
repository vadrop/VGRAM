import Foundation
import UIKit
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
    static func names(_ ru: Bool) -> [String] {
        ru ? ["Северное сияние", "Аметист", "Серебро"] : ["Aurora", "Amethyst", "Silver"]
    }
    static func options(_ id: String, _ ru: Bool) -> [String] {
        if id == "style" { return ru ? ["Линейный", "Радиальный", "Круговой"] : ["Linear", "Radial", "Conic"] }
        return ru ? ["Медленно", "Обычно", "Быстро"] : ["Slow", "Medium", "Fast"]
    }
    static func choice(_ name: String) -> Int {
        min(2, max(0, defaults.integer(forKey: key + name)))
    }
}

func vgGradientSettings(context: AccountContext, favoriteFocus: String? = nil) -> ViewController {
    typealias G = VGGradient
    return vadoGramListController(context: context, title: { $0.hasPrefix("ru") ? "Градиент списка чатов" : "Chat list gradient" }, favoriteScope: "gradient", favoriteFocus: favoriteFocus, sections: { language in
        let ru = language.hasPrefix("ru")
        let styles = G.options("style", ru)
        let speeds = G.options("speed", ru)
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
        let names = G.names(ru)
        var saved: [VadoGramListRow] = [.header(ru ? "Наборы" : "Presets")]
        for (i, title) in names.enumerated() { saved.append(.link(id: "apply/\(i)", title: title, label: G.colors == G.presets[i] ? (ru ? "Выбран" : "Selected") : "")) }
        for i in G.custom.indices {
            saved.append(.link(id: "saved/\(i)", title: (ru ? "Мой градиент " : "My gradient ") + String(i + 1), label: ""))
        }
        saved.append(.link(id: "save", title: ru ? "Сохранить градиент" : "Save gradient", label: ""))
        result.append(VadoGramListSection(saved))
        return result
    }, tap: { id, controller in
        let ru = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode.hasPrefix("ru") }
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
        case "style", "speed":
            let speed = id == "speed"
            let title = speed ? (ru ? "Скорость" : "Speed") : (ru ? "Стиль" : "Style")
            let note = speed ? (ru ? "Выбор скорости включит градиент и переливы." : "Choosing a speed turns on the gradient and animation.") : (ru ? "Выбор стиля включит градиент." : "Choosing a style turns on the gradient.")
            VGGradientChoices(title: title, choices: G.options(id, ru), selected: G.choice(id), note: note) { choice in
                G.defaults.set(true, forKey: G.key + "enabled")
                if speed { G.defaults.set(true, forKey: G.key + "animation") }
                G.change(id, choice)
            }.show(from: controller, context: context)
        case "save":
            var saved = G.custom
            let angle = G.defaults.object(forKey: G.key + "angle") as? NSNumber ?? 135
            saved.append(["colors": G.colors, "angle": angle, "speed": G.choice("speed"), "style": G.choice("style"), "animation": G.defaults.bool(forKey: G.key + "animation")])
            G.change("custom", saved)
        case "apply", "saved":
            let builtin = parts[0] == "apply"
            let saved = G.custom
            guard (builtin ? G.presets.indices.contains(index) : saved.indices.contains(index)) else { return }
            let values: [String: Any] = builtin ? ["colors": G.presets[index]] : saved[index]
            guard let palette = values["colors"] as? [String], (2...6).contains(palette.count) else { return }
            let title = builtin ? G.names(ru)[index] : (ru ? "Мой градиент " : "My gradient ") + String(index + 1)
            let variants = [palette, Array(palette.reversed())]
            let current = variants.firstIndex(of: G.colors)
            VGGradientChoices(title: title, choices: ru ? ["Применить", "Обратный порядок"] : ["Apply", "Reverse colors"], selected: current, palettes: variants, note: ru ? "Выбери порядок цветов для списка чатов." : "Choose a color order for the chat list.") { choice in
                if !builtin {
                    for name in ["angle", "speed", "style", "animation"] { G.defaults.set(values[name], forKey: G.key + name) }
                }
                G.defaults.set(variants[choice], forKey: G.key + "colors")
                G.change("enabled", true)
            }.show(from: controller, context: context)
        default: break
        }
    }, toggle: { id, on in G.change(id, on) })
}

// Keep options visible until an explicit choice. A tap on a preset only
// previews its colors. Dismissing the sheet does not write any preferences.
private final class VGGradientChoices: UITableViewController {
    private let choices: [String]
    private let selected: Int?
    private let palettes: [[String]]
    private let note: String
    private let pick: (Int) -> Void

    init(title: String, choices: [String], selected: Int? = nil, palettes: [[String]] = [], note: String, pick: @escaping (Int) -> Void) {
        self.choices = choices
        self.selected = selected
        self.palettes = palettes
        self.note = note
        self.pick = pick
        super.init(style: .insetGrouped)
        self.title = title
    }

    required init?(coder: NSCoder) { fatalError() }

    func show(from source: ViewController?, context: AccountContext) {
        // Use the same navigation stack as the settings screen, including Telegram's own window.
        if let navigation = source?.navigationController as? NavigationController {
            let rows = choices.enumerated().map { index, option in
                VadoGramListRow.link(id: String(index), title: option, label: selected == index ? "✓" : "")
            }
            let title = self.title ?? ""
            let note = self.note
            let apply = self.pick
            let page = vadoGramListController(context: context, title: { _ in title }, sections: { _ in
                [VadoGramListSection(rows + [.footer(note)])]
            }, tap: { value, controller in
                guard let choice = Int(value), rows.indices.contains(choice) else { return }
                apply(choice)
                _ = controller?.navigationController?.popViewController(animated: true)
            }, toggle: { _, _ in })
            navigation.pushViewController(page)
            return
        }
        guard let window = source?.view.window, var host = window.rootViewController else { return }
        while let presented = host.presentedViewController { host = presented }
        let nav = UINavigationController(rootViewController: self)
        nav.overrideUserInterfaceStyle = source?.view.traitCollection.userInterfaceStyle ?? .unspecified
        nav.view.tintColor = VGQuartz.tint(VGQuartz.color, dark: nav.traitCollection.userInterfaceStyle == .dark)
        nav.modalPresentationStyle = .pageSheet
        if #available(iOS 15.0, *) {
            nav.sheetPresentationController?.detents = [.medium(), .large()]
            nav.sheetPresentationController?.prefersGrabberVisible = true
        }
        host.present(nav, animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 54
    }

    @objc private func cancel() {
        dismiss(animated: true)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { choices.count }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? { note }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        let i = indexPath.row
        var content = cell.defaultContentConfiguration()
        content.text = choices[i]
        content.textProperties.numberOfLines = 0
        if palettes.indices.contains(i) {
            let colors: [CGColor] = palettes[i].compactMap { UInt32($0, radix: 16) }.map { rgb -> CGColor in
                UIColor(red: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: 1).cgColor
            }
            let size = CGSize(width: 88, height: 32)
            content.image = UIGraphicsImageRenderer(size: size).image { renderer in
                UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 10).addClip()
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: nil) {
                    renderer.cgContext.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: size.width, y: 0), options: [])
                }
            }.withRenderingMode(.alwaysOriginal)
        }
        cell.contentConfiguration = content
        cell.accessoryType = i == selected ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        let apply = pick
        dismiss(animated: true) { apply(indexPath.row) }
    }
}
