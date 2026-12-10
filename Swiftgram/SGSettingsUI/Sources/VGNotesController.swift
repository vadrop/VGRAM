import Foundation
import UIKit
import UserNotifications
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import PromptUI

// MARK: VGRAM — Notes: your own sections (for example "Homework") with notes inside. A note can have a due date and
// time; VGRAM then reminds you with a notification at that moment. Everything stays on this phone (UserDefaults).
struct VGNote: Codable, Equatable {
    var id: String
    var section: String
    var text: String
    var due: Double?
    var done: Bool
    var created: Double
    // MARK: VGRAM — Reminders like the iPhone's: a flag, notes under the title, priority, a day without a time
    var flagged: Bool?
    var notes: String?
    var priority: Int?
    var hasTime: Bool?
    var completedAt: Double?

    init(id: String, section: String, text: String, due: Double?, done: Bool, created: Double) {
        self.id = id
        self.section = section
        self.text = text
        self.due = due
        self.done = done
        self.created = created
    }
}

enum VGNotesStore {
    private static let notesKey = "vadogram.notes.items"
    private static let sectionsKey = "vadogram.notes.sections"
    static let changed = Notification.Name("vadogram.notesChanged")

    static var sections: [String] {
        get {
            var stored = UserDefaults.standard.stringArray(forKey: sectionsKey) ?? []
            // MARK: VGRAM — the first list was named in the phone's language («Reminders»); with Telegram in Russian it
            // becomes «Напоминания», the reminders in it too
            if vgNotesRussian(), let index = stored.firstIndex(of: "Reminders"), !stored.contains("Напоминания") {
                stored[index] = "Напоминания"
                UserDefaults.standard.set(stored, forKey: sectionsKey)
                var list = notes
                if list.contains(where: { $0.section == "Reminders" }) {
                    for i in 0 ..< list.count where list[i].section == "Reminders" {
                        list[i].section = "Напоминания"
                    }
                    if let data = try? JSONEncoder().encode(list) {
                        UserDefaults.standard.set(data, forKey: notesKey)
                    }
                }
            }
            if stored.isEmpty {
                // the lists the kept reminders already belong to (an older build named the first one «Заметки»)
                var found: [String] = []
                for note in notes where !found.contains(note.section) {
                    found.append(note.section)
                }
                return found.isEmpty ? [defaultSection] : found
            }
            return stored
        }
        set {
            UserDefaults.standard.set(newValue, forKey: sectionsKey)
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    static var defaultSection: String {
        return vgNotesRussian() ? "Напоминания" : "Reminders"
    }

    static var notes: [VGNote] {
        get {
            guard let data = UserDefaults.standard.data(forKey: notesKey), let notes = try? JSONDecoder().decode([VGNote].self, from: data) else {
                return []
            }
            return notes
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: notesKey)
            }
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    static func save(_ note: VGNote) {
        var all = notes
        if let index = all.firstIndex(where: { $0.id == note.id }) {
            all[index] = note
        } else {
            all.append(note)
        }
        notes = all
        scheduleReminder(note)
    }

    static func remove(id: String) {
        notes = notes.filter { $0.id != id }
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["vg-note-" + id])
    }

    static func removeSection(_ section: String) {
        for note in notes where note.section == section {
            UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: ["vg-note-" + note.id])
        }
        notes = notes.filter { $0.section != section }
        sections = sections.filter { $0 != section }
    }

    static func scheduleReminder(_ note: VGNote) {
        let identifier = "vg-note-" + note.id
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [identifier])
        guard !note.done, let due = note.due, due > Date().timeIntervalSince1970 else {
            return
        }
        center.requestAuthorization(options: [.alert, .sound, .badge], completionHandler: { _, _ in
            let content = UNMutableNotificationContent()
            content.title = note.text
            content.body = note.notes ?? note.section
            content.sound = .default
            content.threadIdentifier = "vg-notes"
            let components = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: Date(timeIntervalSince1970: due))
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger), withCompletionHandler: nil)
        })
    }
}

private final class VGNotesArguments {
    let openSection: (String) -> Void
    let addSection: () -> Void
    let openNote: (VGNote) -> Void
    let addNote: () -> Void
    let removeSection: () -> Void
    let toggleNote: (VGNote) -> Void
    let deleteNote: (VGNote) -> Void

    init(openSection: @escaping (String) -> Void, addSection: @escaping () -> Void, openNote: @escaping (VGNote) -> Void, addNote: @escaping () -> Void, removeSection: @escaping () -> Void, toggleNote: @escaping (VGNote) -> Void = { _ in }, deleteNote: @escaping (VGNote) -> Void = { _ in }) {
        self.openSection = openSection
        self.addSection = addSection
        self.openNote = openNote
        self.addNote = addNote
        self.removeSection = removeSection
        self.toggleNote = toggleNote
        self.deleteNote = deleteNote
    }
}

private enum VGNotesEntry: ItemListNodeEntry {
    case section(index: Int, name: String, label: String)
    case addSection(String)
    case note(index: Int, note: VGNote, label: String)
    case addNote(String)
    case info(String)
    case removeSection(String)
    case export(String)

    var section: ItemListSectionId {
        switch self {
        case .section, .note:
            return 0
        case .addSection, .addNote, .export:
            return 1
        case .info:
            return 2
        case .removeSection:
            return 3
        }
    }

    var stableId: Int {
        switch self {
        case let .section(index, _, _), let .note(index, _, _):
            return 10 + index
        case .addNote:
            return 1
        case .addSection:
            return 5
        case .export:
            return 6
        case .info:
            return 2
        case .removeSection:
            return 3
        }
    }

    static func <(lhs: VGNotesEntry, rhs: VGNotesEntry) -> Bool {
        if lhs.section != rhs.section {
            return lhs.section < rhs.section
        }
        return lhs.stableId < rhs.stableId
    }

    static func ==(lhs: VGNotesEntry, rhs: VGNotesEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.section(li, ln, ll), .section(ri, rn, rl)):
            return li == ri && ln == rn && ll == rl
        case let (.note(li, ln, ll), .note(ri, rn, rl)):
            return li == ri && ln == rn && ll == rl
        case let (.addSection(l), .addSection(r)), let (.addNote(l), .addNote(r)), let (.info(l), .info(r)), let (.removeSection(l), .removeSection(r)), let (.export(l), .export(r)):
            return l == r
        default:
            return false
        }
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGNotesArguments
        switch self {
        case let .section(_, name, label):
            let ru = presentationData.strings.baseLanguageCode == "ru"
            let title: String
            let icon: UIImage?
            switch name {
            case vgNotesCompletedSectionId:
                title = ru ? "Завершено" : "Completed"
                icon = vgNotesListIcon(symbol: "checkmark", color: 0x8e8e93)
            case vgNotesAllSectionId:
                title = ru ? "Все" : "All"
                icon = vgNotesListIcon(symbol: "tray.fill", color: 0x3a3a3c)
            case vgNotesScheduledSectionId:
                title = ru ? "Запланировано" : "Scheduled"
                icon = vgNotesListIcon(symbol: "calendar", color: 0xff3b30)
            default:
                title = name
                icon = vgNotesListIcon(symbol: "list.bullet", color: vgNotesListColor(name))
            }
            return ItemListDisclosureItem(presentationData: presentationData, icon: icon, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.openSection(name)
            })
        case let .addSection(text):
            return ItemListActionItem(presentationData: presentationData, title: text, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.addSection()
            })
        case let .note(_, note, label):
            // MARK: VGRAM — like Apple Reminders (item 152): a round circle on the left; a done note stays where it is,
            // struck through, and is also listed in "Completed"; unchecking it makes it open again. Swipe for Edit and Delete.
            let isRussian = presentationData.strings.baseLanguageCode == "ru"
            return ItemListCheckboxItem(presentationData: presentationData, icon: nil, title: note.done ? vgStruckThrough(note.text) : note.text, subtitle: label, style: .left, color: note.done ? .secondary : .accent, checked: note.done, zeroSeparatorInsets: false, sectionId: self.section, action: {
                arguments.toggleNote(note)
            }, deleteAction: {
                arguments.deleteNote(note)
            }, vgEditAction: {
                arguments.openNote(note)
            }, vgEditTitle: isRussian ? "Изменить" : "Edit")
        case let .addNote(text):
            return ItemListActionItem(presentationData: presentationData, title: text, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.addNote()
            })
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .removeSection(text):
            return ItemListActionItem(presentationData: presentationData, title: text, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.removeSection()
            })
        case let .export(text):
            return ItemListActionItem(presentationData: presentationData, title: text, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                vgShareAllNotes(ru: presentationData.strings.baseLanguageCode == "ru")
            })
        }
    }
}

/// Text with a line through every character (Apple Notes style for finished items).
private func vgStruckThrough(_ text: String) -> String {
    var result = ""
    for character in text {
        result.append(character)
        if !character.isWhitespace {
            result.append("\u{0336}")
        }
    }
    return result
}

/// The automatic folder that holds finished notes from every section.
let vgNotesCompletedSectionId = "\u{1F}completed"
/// Smart lists, as in Reminders: every open note, and open notes with a due date.
let vgNotesAllSectionId = "\u{1F}all"
let vgNotesScheduledSectionId = "\u{1F}scheduled"

private let vgNotesListColors: [UInt32] = [0x007aff, 0xff9500, 0x34c759, 0xaf52de, 0xff2d55, 0x30b0c7, 0xffcc00, 0x5856d6, 0xa2845e]

/// A steady colour for a list, from its name.
private func vgNotesListColor(_ name: String) -> UInt32 {
    var seed: UInt32 = 5381
    for scalar in name.unicodeScalars {
        seed = (seed &* 33) &+ scalar.value
    }
    return vgNotesListColors[Int(seed % UInt32(vgNotesListColors.count))]
}

/// A round coloured icon with a white symbol, like the lists in Reminders.
private func vgNotesListIcon(symbol: String, color: UInt32) -> UIImage? {
    let side: CGFloat = 30.0
    let configuration = UIImage.SymbolConfiguration(pointSize: 14.0, weight: .bold)
    let glyph = UIImage(systemName: symbol, withConfiguration: configuration)
    let background = UIColor(red: CGFloat((color >> 16) & 0xff) / 255.0, green: CGFloat((color >> 8) & 0xff) / 255.0, blue: CGFloat(color & 0xff) / 255.0, alpha: 1.0)
    return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
        background.setFill()
        UIBezierPath(ovalIn: CGRect(x: 0.0, y: 0.0, width: side, height: side)).fill()
        if let glyph {
            let size = glyph.size
            glyph.withTintColor(.white, renderingMode: .alwaysOriginal).draw(in: CGRect(x: (side - size.width) / 2.0, y: (side - size.height) / 2.0, width: size.width, height: size.height))
        }
    }
}

private func vgDueText(_ due: Double?, ru: Bool) -> String {
    guard let due else {
        return ru ? "Без срока" : "No due date"
    }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    let text = formatter.string(from: Date(timeIntervalSince1970: due))
    if due < Date().timeIntervalSince1970 {
        return (ru ? "Срок прошёл · " : "Overdue · ") + text
    }
    return (ru ? "До " : "Due ") + text
}

private func vgNotesChanges() -> Signal<Int, NoError> {
    return Signal { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: VGNotesStore.changed, object: nil, queue: .main, using: { _ in
            subscriber.putNext(0)
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

/// A small sheet with the system date-and-time picker: Done keeps the date, Remove clears it.
private final class VGDuePickerController: UIViewController {
    private let picker = UIDatePicker()
    private let initial: Date
    private let ru: Bool
    private let completion: (Date?, Bool) -> Void

    init(initial: Date, ru: Bool, completion: @escaping (Date?, Bool) -> Void) {
        self.initial = initial
        self.ru = ru
        self.completion = completion
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .systemBackground
        self.picker.datePickerMode = .dateAndTime
        if #available(iOS 14.0, *) {
            self.picker.preferredDatePickerStyle = .inline
        }
        self.picker.date = self.initial
        self.picker.minuteInterval = 5
        self.picker.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(self.picker)

        let done = UIButton(type: .system)
        done.setTitle(self.ru ? "Готово" : "Done", for: .normal)
        done.titleLabel?.font = UIFont.boldSystemFont(ofSize: 17.0)
        done.addTarget(self, action: #selector(self.donePressed), for: .touchUpInside)
        let remove = UIButton(type: .system)
        remove.setTitle(self.ru ? "Без срока" : "No due date", for: .normal)
        remove.setTitleColor(.systemRed, for: .normal)
        remove.addTarget(self, action: #selector(self.removePressed), for: .touchUpInside)
        let stack = UIStackView(arrangedSubviews: [remove, done])
        stack.axis = .horizontal
        stack.distribution = .equalSpacing
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor, constant: 12.0),
            stack.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 20.0),
            stack.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -20.0),
            self.picker.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 8.0),
            self.picker.leadingAnchor.constraint(equalTo: self.view.leadingAnchor, constant: 12.0),
            self.picker.trailingAnchor.constraint(equalTo: self.view.trailingAnchor, constant: -12.0)
        ])
    }

    @objc private func donePressed() {
        let date = self.picker.date
        self.dismiss(animated: true, completion: { [completion] in
            completion(date, true)
        })
    }

    @objc private func removePressed() {
        self.dismiss(animated: true, completion: { [completion] in
            completion(nil, true)
        })
    }
}

private func vgPresentDuePicker(from controller: ViewController?, note: VGNote, ru: Bool) {
    let initial = note.due.map { Date(timeIntervalSince1970: $0) } ?? Date().addingTimeInterval(3600.0)
    let picker = VGDuePickerController(initial: initial, ru: ru, completion: { date, _ in
        var updated = note
        updated.due = date?.timeIntervalSince1970
        VGNotesStore.save(updated)
    })
    if #available(iOS 15.0, *) {
        picker.sheetPresentationController?.detents = [.medium(), .large()]
    }
    controller?.view.window?.rootViewController?.present(picker, animated: true)
}

private func vgNotesSectionController(context: AccountContext, section: String) -> ViewController {
    let isCompletedFolder = section == vgNotesCompletedSectionId
    let isAllFolder = section == vgNotesAllSectionId
    let isScheduledFolder = section == vgNotesScheduledSectionId
    let isSmartFolder = isCompletedFolder || isAllFolder || isScheduledFolder
    var presentControllerImpl: ((ViewController) -> Void)?
    var popImpl: (() -> Void)?
    weak var controllerRef: ViewController?

    let arguments = VGNotesArguments(openSection: { _ in }, addSection: {
        // In a list the "add section" row is the Show / Hide completed switch.
        let current = (UserDefaults.standard.object(forKey: "vadogram.notes.showCompleted") as? Bool) ?? true
        UserDefaults.standard.set(!current, forKey: "vadogram.notes.showCompleted")
        NotificationCenter.default.post(name: VGNotesStore.changed, object: nil)
    }, openNote: { note in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode == "ru"
        let sheet = ActionSheetController(presentationData: presentationData)
        sheet.setItemGroups([
            ActionSheetItemGroup(items: [
                ActionSheetTextItem(title: vgDueText(note.due, ru: ru)),
                ActionSheetButtonItem(title: ru ? "Изменить текст" : "Edit text", action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    presentControllerImpl?(promptController(context: context, text: ru ? "Заметка" : "Note", value: note.text, characterLimit: 4000, apply: { value in
                        if let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            var updated = note
                            updated.text = value
                            VGNotesStore.save(updated)
                        }
                    }))
                }),
                ActionSheetButtonItem(title: ru ? "Срок и напоминание" : "Due date and reminder", action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    vgPresentDuePicker(from: controllerRef, note: note, ru: ru)
                }),
                ActionSheetButtonItem(title: note.done ? (ru ? "Снять отметку «Сделано»" : "Mark as not done") : (ru ? "Сделано" : "Done"), action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    var updated = note
                    updated.done = !note.done
                    VGNotesStore.save(updated)
                }),
                ActionSheetButtonItem(title: ru ? "Удалить" : "Delete", color: .destructive, action: { [weak sheet] in
                    sheet?.dismissAnimated()
                    VGNotesStore.remove(id: note.id)
                })
            ]),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, action: { [weak sheet] in
                sheet?.dismissAnimated()
            })])
        ])
        presentControllerImpl?(sheet)
    }, addNote: {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode == "ru"
        presentControllerImpl?(promptController(context: context, text: ru ? "Новая заметка" : "New note", value: nil, characterLimit: 4000, apply: { value in
            guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return
            }
            let note = VGNote(id: UUID().uuidString, section: section, text: value, due: nil, done: false, created: Date().timeIntervalSince1970)
            VGNotesStore.save(note)
            let ask = textAlertController(context: context, title: nil, text: ru ? "Поставить срок и напоминание?" : "Set a due date and reminder?", actions: [
                TextAlertAction(type: .genericAction, title: ru ? "Без срока" : "No", action: {}),
                TextAlertAction(type: .defaultAction, title: ru ? "Выбрать" : "Choose", action: {
                    vgPresentDuePicker(from: controllerRef, note: note, ru: ru)
                })
            ])
            presentControllerImpl?(ask)
        }))
    }, removeSection: {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode == "ru"
        presentControllerImpl?(textAlertController(context: context, title: nil, text: ru ? "Удалить раздел «\(section)» со всеми заметками?" : "Delete the section \"\(section)\" with all its notes?", actions: [
            TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: ru ? "Удалить" : "Delete", action: {
                VGNotesStore.removeSection(section)
                popImpl?()
            })
        ]))
    }, toggleNote: { note in
        // Done: struck through and off to "Completed"; unchecked there: back to its own section, not done.
        var updated = note
        updated.done = !note.done
        VGNotesStore.save(updated)
    }, deleteNote: { note in
        VGNotesStore.remove(id: note.id)
    })

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, vgNotesChanges())
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let ru = presentationData.strings.baseLanguageCode == "ru"
        var entries: [VGNotesEntry] = []
        // A done note stays in its own list (struck through, below the open ones) while "Show completed" is on.
        let showCompleted = (UserDefaults.standard.object(forKey: "vadogram.notes.showCompleted") as? Bool) ?? true
        let notes = VGNotesStore.notes.filter { note in
            if isCompletedFolder {
                return note.done
            }
            if isAllFolder {
                return !note.done || showCompleted
            }
            if isScheduledFolder {
                return note.due != nil && (!note.done || showCompleted)
            }
            return note.section == section && (!note.done || showCompleted)
        }.sorted { a, b in
            if a.done != b.done {
                return !a.done
            }
            switch (a.due, b.due) {
            case let (l?, r?):
                return l < r
            case (.some, .none):
                return true
            case (.none, .some):
                return false
            default:
                return a.created > b.created
            }
        }
        for (index, note) in notes.enumerated() {
            entries.append(.note(index: index, note: note, label: isSmartFolder ? (note.due != nil && !note.done ? note.section + " · " + vgDueText(note.due, ru: ru) : note.section) : vgDueText(note.due, ru: ru)))
        }
        if isAllFolder || isScheduledFolder {
            let doneHere = VGNotesStore.notes.filter { $0.done && (isAllFolder || $0.due != nil) }.count
            if doneHere > 0 {
                entries.append(.addSection(showCompleted ? (ru ? "Скрыть завершённые" : "Hide completed") : (ru ? "Показать завершённые (\(doneHere))" : "Show completed (\(doneHere))")))
            }
            // MARK: VGRAM — no grey how-to text under the notes (item 221)
        } else if isCompletedFolder {
            entries.append(.info(notes.isEmpty ? (ru ? "Здесь появятся выполненные заметки." : "Finished notes show up here.") : (ru ? "Сними галочку, и заметка вернётся в свой раздел. Смахни влево, чтобы изменить или удалить." : "Uncheck a note to send it back to its section. Swipe left to edit or delete.")))
        } else {
            entries.append(.addNote(ru ? "＋ Новая заметка" : "＋ New note"))
            let doneHere = VGNotesStore.notes.filter { $0.section == section && $0.done }.count
            if doneHere > 0 {
                entries.append(.addSection(showCompleted ? (ru ? "Скрыть завершённые" : "Hide completed") : (ru ? "Показать завершённые (\(doneHere))" : "Show completed (\(doneHere))")))
            }
            entries.append(.info(ru ? "Нажми на кружок — заметка выполнена: она остаётся здесь зачёркнутой, а ещё видна в «Завершено». Снова нажми — вернётся. Смахни влево, чтобы изменить, поставить срок или удалить." : "Tap the circle to check a note off: it stays here struck through and also shows in Completed. Tap again to bring it back. Swipe left to edit, set a due date or delete."))
            entries.append(.removeSection(ru ? "Удалить раздел" : "Delete section"))
        }
        let sectionTitle = isCompletedFolder ? (ru ? "Завершено" : "Completed") : (isAllFolder ? (ru ? "Все" : "All") : (isScheduledFolder ? (ru ? "Запланировано" : "Scheduled") : section))
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(sectionTitle), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    controllerRef = controller
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    popImpl = { [weak controller] in
        let _ = controller?.navigationController?.popViewController(animated: true)
    }
    return controller
}

public func vgNotesController(context: AccountContext) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    var pushImpl: ((ViewController) -> Void)?

    let arguments = VGNotesArguments(openSection: { section in
        pushImpl?(vgNotesSectionController(context: context, section: section))
    }, addSection: {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let ru = presentationData.strings.baseLanguageCode == "ru"
        presentControllerImpl?(promptController(context: context, text: ru ? "Название раздела, например «Домашка»" : "Section name, for example \"Homework\"", value: nil, characterLimit: 60, apply: { value in
            guard let value else {
                return
            }
            let name = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty || VGNotesStore.sections.contains(name) {
                return
            }
            VGNotesStore.sections = VGNotesStore.sections + [name]
        }))
    }, openNote: { _ in }, addNote: {}, removeSection: {})

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, vgNotesChanges())
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let ru = presentationData.strings.baseLanguageCode == "ru"
        let notes = VGNotesStore.notes
        var entries: [VGNotesEntry] = []
        // MARK: VGRAM — Reminders-style: smart lists first (All, Scheduled, Completed), then your own coloured lists
        let openCount = notes.filter { !$0.done }.count
        let scheduledCount = notes.filter { !$0.done && $0.due != nil }.count
        let doneCount = notes.filter { $0.done }.count
        entries.append(.section(index: 0, name: vgNotesAllSectionId, label: "\(openCount)"))
        entries.append(.section(index: 1, name: vgNotesScheduledSectionId, label: "\(scheduledCount)"))
        entries.append(.section(index: 2, name: vgNotesCompletedSectionId, label: "\(doneCount)"))
        for (index, section) in VGNotesStore.sections.enumerated() {
            let open = notes.filter { $0.section == section && !$0.done }.count
            entries.append(.section(index: 3 + index, name: section, label: "\(open)"))
        }
        entries.append(.addSection(ru ? "Новый раздел" : "New section"))
        if !notes.isEmpty {
            entries.append(.export(ru ? "Поделиться всеми заметками" : "Share all notes"))
        }
        entries.append(.info(ru ? "Выполненные заметки собираются в «Завершено». Свои разделы с заметками. У заметки может быть срок: VGRAM напомнит уведомлением. Всё хранится только на этом телефоне." : "Your own sections with notes. A note can have a due date: VGRAM reminds you with a notification. Everything stays on this phone."))
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(ru ? "Заметки" : "Notes"), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    pushImpl = { [weak controller] c in
        (controller?.navigationController as? NavigationController)?.pushViewController(c)
    }
    return controller
}


// MARK: VGRAM — every note as plain text, grouped by section, handed to the share sheet (nothing is sent by itself)
private func vgShareAllNotes(ru: Bool) {
    let notes = VGNotesStore.notes
    var lines: [String] = []
    for section in VGNotesStore.sections {
        let inSection = notes.filter { $0.section == section && !$0.done }
        if inSection.isEmpty {
            continue
        }
        lines.append(section.uppercased())
        for note in inSection {
            lines.append("☐ " + note.text)
        }
        lines.append("")
    }
    let done = notes.filter { $0.done }
    if !done.isEmpty {
        lines.append(ru ? "ЗАВЕРШЕНО" : "COMPLETED")
        for note in done {
            lines.append("☑ " + note.text)
        }
    }
    let text = lines.joined(separator: "\n")
    let keyWindow = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first(where: { $0.isKeyWindow })
    guard var host = keyWindow?.rootViewController else {
        return
    }
    while let presented = host.presentedViewController {
        host = presented
    }
    let activity = UIActivityViewController(activityItems: [text], applicationActivities: nil)
    if let popover = activity.popoverPresentationController {
        popover.sourceView = host.view
        popover.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.midY, width: 1.0, height: 1.0)
    }
    host.present(activity, animated: true)
}

// MARK: VGRAM — "To notes" in the message menu: the message text becomes a new note in the first section
public func vgAddNoteFromMessage(text: String) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
        return
    }
    let section = VGNotesStore.sections.first ?? VGNotesStore.defaultSection
    VGNotesStore.save(VGNote(id: UUID().uuidString, section: section, text: String(trimmed.prefix(4000)), due: nil, done: false, created: Date().timeIntervalSince1970))
}

/// MARK: VGRAM — Telegram's language (remembered by the app), else the phone's
func vgNotesRussian() -> Bool {
    if let value = UserDefaults.standard.object(forKey: "vadogram.langRu") as? Bool {
        return value
    }
    return Locale.preferredLanguages.first?.hasPrefix("ru") == true
}
