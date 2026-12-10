// MARK: VGRAM — item 281: «Изменить» at the end of the «three lines» menu in the chat list header. It opens a list of
// everything the menu can hold: each item can be shown or hidden with its switch and dragged to another place.
// Turning on an item that is off in VGRAM's settings turns that setting on too.
import Foundation
import UIKit
import SGSimpleSettings

struct VGHeaderMenuCatalogItem {
    let id: String
    let ru: String
    let en: String
    let symbol: String
}

let vgHeaderMenuCatalog: [VGHeaderMenuCatalogItem] = [
    VGHeaderMenuCatalogItem(id: "vgActivity", ru: "Удалённые и изменённые", en: "Deleted and edited", symbol: "clock.arrow.circlepath"),
    VGHeaderMenuCatalogItem(id: "vgNotes", ru: "Напоминания", en: "Reminders", symbol: "checklist"),
    VGHeaderMenuCatalogItem(id: "vgINotes", ru: "Заметки", en: "Notes", symbol: "note.text"),
    VGHeaderMenuCatalogItem(id: "vgBookmarks", ru: "Закладки", en: "Bookmarks", symbol: "bookmark"),
    VGHeaderMenuCatalogItem(id: "vgMusic", ru: "Музыка", en: "Music", symbol: "music.note.list"),
    VGHeaderMenuCatalogItem(id: "vgCallRecordings", ru: "Записи звонков", en: "Call recordings", symbol: "waveform.circle"),
    VGHeaderMenuCatalogItem(id: "vgAssistant", ru: "Ассистент", en: "Assistant", symbol: "sparkles"),
    VGHeaderMenuCatalogItem(id: "vgReadAll", ru: "Прочитать всё", en: "Read all", symbol: "checkmark.circle"),
    VGHeaderMenuCatalogItem(id: "vgReadLocally", ru: "Прочитать всё локально", en: "Read all locally", symbol: "eye.slash.circle"),
    VGHeaderMenuCatalogItem(id: "vgHiddenChats", ru: "Скрытые чаты", en: "Hidden chats", symbol: "eye.slash"),
    VGHeaderMenuCatalogItem(id: "vgSettings", ru: "VGRAM", en: "VGRAM", symbol: "gearshape")
]

private let vgHeaderMenuOrderKey = "vadogram.headerMenuOrder"
private let vgHeaderMenuHiddenKey = "vadogram.headerMenuHidden"

/// The id of a menu entry without its «has something new» ending.
func vgHeaderMenuBaseId(_ id: String) -> String {
    if id.hasSuffix("New") {
        return String(id.dropLast(3))
    }
    return id
}

private var vgHeaderMenuOrder: [String] {
    let saved = UserDefaults.standard.stringArray(forKey: vgHeaderMenuOrderKey) ?? []
    var order = saved.filter { id in vgHeaderMenuCatalog.contains(where: { $0.id == id }) }
    for item in vgHeaderMenuCatalog where !order.contains(item.id) {
        order.append(item.id)
    }
    return order
}

private var vgHeaderMenuHidden: Set<String> {
    return Set(UserDefaults.standard.stringArray(forKey: vgHeaderMenuHiddenKey) ?? [])
}

/// Leaves out what was hidden and puts the rest in the saved order.
func vgArrangeHeaderMenu<T>(_ entries: [T], id: (T) -> String) -> [T] {
    let hidden = vgHeaderMenuHidden
    let order = vgHeaderMenuOrder
    let visible = entries.filter { !hidden.contains(vgHeaderMenuBaseId(id($0))) }
    return visible.enumerated().sorted { lhs, rhs in
        let l = order.firstIndex(of: vgHeaderMenuBaseId(id(lhs.element))) ?? Int.max
        let r = order.firstIndex(of: vgHeaderMenuBaseId(id(rhs.element))) ?? Int.max
        if l != r {
            return l < r
        }
        return lhs.offset < rhs.offset
    }.map { $0.element }
}

/// Whether the item can show at all: its own switch in VGRAM's settings.
private func vgHeaderMenuFeatureOn(_ id: String) -> Bool {
    switch id {
    case "vgActivity":
        return VadoGramSettings.activityButton
    case "vgNotes":
        return VadoGramSettings.notesButton
    case "vgBookmarks":
        return VadoGramSettings.bookmarksButton
    case "vgMusic":
        return VadoGramSettings.musicMenu
    case "vgCallRecordings":
        return VadoGramSettings.callRecordingsButton
    case "vgAssistant":
        return VadoGramSettings.assistantButton
    case "vgHiddenChats":
        return VadoGramSettings.hiddenChatsEnabled
    case "vgSettings":
        return !VadoGramSettings.hideModButton
    default:
        return true
    }
}

private func vgHeaderMenuTurnFeatureOn(_ id: String) {
    switch id {
    case "vgActivity":
        VadoGramSettings.activityButton = true
    case "vgNotes":
        VadoGramSettings.notesButton = true
    case "vgBookmarks":
        VadoGramSettings.bookmarksButton = true
    case "vgMusic":
        VadoGramSettings.musicMenu = true
    case "vgCallRecordings":
        VadoGramSettings.callRecordingsButton = true
    case "vgAssistant":
        VadoGramSettings.assistantButton = true
    case "vgSettings":
        VadoGramSettings.hideModButton = false
    default:
        break
    }
}

final class VGHeaderMenuEditController: UITableViewController {
    private let ru: Bool
    private var order: [String]
    private var hidden: Set<String>
    var onDone: (() -> Void)?

    init(ru: Bool, isDark: Bool) {
        self.ru = ru
        // Hidden chats only when they are set up: they are switched on in their own settings
        self.order = vgHeaderMenuOrder.filter { $0 != "vgHiddenChats" || VadoGramSettings.hiddenChatsEnabled }
        var hidden = vgHeaderMenuHidden
        for id in self.order where !vgHeaderMenuFeatureOn(id) {
            hidden.insert(id)
        }
        self.hidden = hidden
        super.init(style: .insetGrouped)
        self.overrideUserInterfaceStyle = isDark ? .dark : .light
        self.title = ru ? "Меню «три полоски»" : "«Three lines» menu"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "item")
        self.tableView.isEditing = true
        self.tableView.allowsSelectionDuringEditing = true
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(self.donePressed))
    }

    @objc private func donePressed() {
        self.save()
        self.dismiss(animated: true)
        self.onDone?()
    }

    private func save() {
        var savedOrder = self.order
        for item in vgHeaderMenuCatalog where !savedOrder.contains(item.id) {
            savedOrder.append(item.id)
        }
        UserDefaults.standard.set(savedOrder, forKey: vgHeaderMenuOrderKey)
        UserDefaults.standard.set(Array(self.hidden), forKey: vgHeaderMenuHiddenKey)
        NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.order.count
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return self.ru ? "Переключатель — показывать пункт в меню или нет. Перетащи за ☰ справа, чтобы поменять порядок. «Чаты» собирают в себе удалённые, закладки, прочтение и скрытые чаты." : "The switch shows or hides the item. Drag by ☰ on the right to change the order. «Chats» groups deleted, bookmarks, reading and hidden chats."
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "item", for: indexPath)
        let id = self.order[indexPath.row]
        let item = vgHeaderMenuCatalog.first(where: { $0.id == id })
        var content = cell.defaultContentConfiguration()
        content.text = item.map { self.ru ? $0.ru : $0.en } ?? id
        content.image = item.flatMap { UIImage(systemName: $0.symbol) }
        cell.contentConfiguration = content
        cell.selectionStyle = .none
        let toggle = UISwitch()
        toggle.isOn = !self.hidden.contains(id)
        toggle.tag = indexPath.row
        toggle.addTarget(self, action: #selector(self.switchChanged(_:)), for: .valueChanged)
        cell.editingAccessoryView = toggle
        cell.accessoryView = toggle
        return cell
    }

    @objc private func switchChanged(_ sender: UISwitch) {
        guard sender.tag >= 0, sender.tag < self.order.count else {
            return
        }
        let id = self.order[sender.tag]
        if sender.isOn {
            self.hidden.remove(id)
            if !vgHeaderMenuFeatureOn(id) {
                vgHeaderMenuTurnFeatureOn(id)
            }
        } else {
            self.hidden.insert(id)
        }
        self.save()
    }

    override func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        return .none
    }

    override func tableView(_ tableView: UITableView, shouldIndentWhileEditingRowAt indexPath: IndexPath) -> Bool {
        return false
    }

    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        return true
    }

    override func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        let id = self.order.remove(at: sourceIndexPath.row)
        self.order.insert(id, at: destinationIndexPath.row)
        self.save()
        // The switches keep their row numbers
        tableView.reloadData()
    }
}

/// Shows the editor over the app.
func vgPresentHeaderMenuEditor(from view: UIView?, ru: Bool, isDark: Bool) {
    guard var top = view?.window?.rootViewController else {
        return
    }
    while let presented = top.presentedViewController {
        top = presented
    }
    let controller = VGHeaderMenuEditController(ru: ru, isDark: isDark)
    let navigation = UINavigationController(rootViewController: controller)
    navigation.overrideUserInterfaceStyle = isDark ? .dark : .light
    top.present(navigation, animated: true)
}
