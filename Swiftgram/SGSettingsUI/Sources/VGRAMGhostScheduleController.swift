import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import ItemListUI
import SGSimpleSettings

/// One stable route for the schedule row, search index and migrated old Studio favorites.
let vgGhostScheduleFavoriteId = "pin/ghost/schedule"

private func vgScheduleText(_ lang: String, _ ru: String, _ en: String) -> String {
    return lang.hasPrefix("ru") ? ru : en
}

/// UI observes the model's boundary timer; it does not maintain another schedule.
func vgGhostScheduleRefreshSignal() -> Signal<Int, NoError> {
    return Signal { subscriber in
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            VGRAMGhostSchedule.didChange,
            UIApplication.didBecomeActiveNotification,
            UIApplication.significantTimeChangeNotification,
            Notification.Name("NSSystemTimeZoneDidChangeNotification"),
            Notification.Name("NSCalendarDayChangedNotification")
        ]
        let observers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                subscriber.putNext(0)
            }
        }
        subscriber.putNext(0)
        return ActionDisposable {
            for observer in observers {
                center.removeObserver(observer)
            }
        }
    }
}

private func vgScheduleTransitionLabel(_ date: Date, lang: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: lang)
    formatter.timeZone = .current
    formatter.setLocalizedDateFormatFromTemplate("EEEjm")
    return formatter.string(from: date)
}

func vgGhostScheduleShortStatus(lang: String, now: Date = Date()) -> String {
    let schedule = SGSimpleSettings.shared.ghostSchedule
    if !schedule.enabled { return vgScheduleText(lang, "Выкл.", "Off") }
    if schedule.days.isEmpty { return vgScheduleText(lang, "Нет дней", "No days") }
    if schedule.features.isEmpty { return vgScheduleText(lang, "Нет функций", "No features") }
    if let pause = schedule.pausedUntil, pause > now { return vgScheduleText(lang, "Пауза", "Paused") }
    if schedule.isActive(at: now) { return vgScheduleText(lang, "Действует", "Active") }
    if let next = schedule.nextTransition(after: now) {
        return vgScheduleTransitionLabel(next, lang: lang)
    }
    return vgScheduleText(lang, "Ожидание", "Waiting")
}

private func vgGhostScheduleStatus(_ schedule: VGRAMGhostSchedule, lang: String, now: Date = Date()) -> String {
    func t(_ ru: String, _ en: String) -> String { vgScheduleText(lang, ru, en) }
    guard schedule.enabled else {
        return t("Расписание выключено. Действуют сохранённые ручные настройки.", "Schedule off. Your saved manual settings apply.")
    }
    if schedule.days.isEmpty {
        return t("Нет выбранных дней. По расписанию ничего не включится.", "No days selected. Nothing will activate on schedule.")
    }
    if schedule.features.isEmpty {
        return t("Нет выбранных функций. По расписанию ничего не включится.", "No features selected. Nothing will activate on schedule.")
    }
    let next = schedule.nextTransition(after: now).map { vgScheduleTransitionLabel($0, lang: lang) }
    if let pause = schedule.pausedUntil, pause > now {
        let until = vgScheduleTransitionLabel(pause, lang: lang)
        return t("Пауза до \(until).", "Paused until \(until).") + (next.map { " " + t("Следующее включение: \($0).", "Next activation: \($0).") } ?? "")
    }
    if schedule.isActive(at: now) {
        if let next { return t("Сейчас действует. Следующее выключение: \(next).", "Active now. Next deactivation: \(next).") }
        return t("Сейчас действует без перерыва.", "Active continuously.")
    }
    if let next { return t("Сейчас не действует. Следующее включение: \(next).", "Inactive now. Next activation: \(next).") }
    return t("Сейчас не действует. Проверь выбранные дни и время.", "Inactive now. Check the selected days and time.")
}

/// The picker works with a wall-clock minute, rather than a real date that
/// might be skipped/repeated on the day DST changes. The model applies that
/// minute in the current local time zone when evaluating the actual schedule.
private var vgScheduleClockCalendar: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
}

private func vgScheduleClockDate(_ minute: Int) -> Date {
    let value = min(1439, max(0, minute))
    return vgScheduleClockCalendar.date(from: DateComponents(year: 2001, month: 1, day: 1, hour: value / 60, minute: value % 60)) ?? Date(timeIntervalSince1970: 0)
}

private func vgScheduleClockLabel(_ minute: Int, lang: String) -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: lang)
    formatter.calendar = vgScheduleClockCalendar
    formatter.timeZone = vgScheduleClockCalendar.timeZone
    formatter.timeStyle = .short
    formatter.dateStyle = .none
    return formatter.string(from: vgScheduleClockDate(minute))
}

private func vgScheduleWeekday(_ day: Int, lang: String, short: Bool) -> String {
    let russian = ["Понедельник", "Вторник", "Среда", "Четверг", "Пятница", "Суббота", "Воскресенье"]
    let russianShort = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]
    let english = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
    let englishShort = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    guard (1...7).contains(day) else { return "" }
    return (lang.hasPrefix("ru") ? (short ? russianShort : russian) : (short ? englishShort : english))[day - 1]
}

private func vgScheduleDaysLabel(_ days: Set<Int>, lang: String) -> String {
    if days == VGRAMGhostSchedule.allDays { return vgScheduleText(lang, "Каждый день", "Every day") }
    if days.isEmpty { return vgScheduleText(lang, "Нет дней", "No days") }
    if days == Set(1...5) { return vgScheduleText(lang, "Пн–Пт", "Mon–Fri") }
    if days.count > 4 { return vgScheduleText(lang, "\(days.count) дн.", "\(days.count) days") }
    return days.sorted().map { vgScheduleWeekday($0, lang: lang, short: true) }.joined(separator: ", ")
}

private func vgScheduleFeatureTitle(_ feature: VGRAMGhostSchedule.Feature, lang: String) -> String {
    switch feature {
    case .readReceipts: return vgScheduleText(lang, "Не отмечать прочитанным", "Don't mark as read")
    case .typing: return vgScheduleText(lang, "Не показывать набор текста", "Hide typing status")
    case .online: return vgScheduleText(lang, "Не показывать статус «В сети»", "Hide online status")
    case .stories: return vgScheduleText(lang, "Незаметный просмотр историй", "Private story viewing")
    }
}

private enum VGScheduleAction: Equatable {
    case enabled, start, end, repeatDays, allDays, day(Int), feature(VGRAMGhostSchedule.Feature)
}

private enum VGScheduleContent: Equatable {
    case header(String)
    case footer(String)
    case toggle(VGScheduleAction, String, Bool)
    case link(VGScheduleAction, String, String, Bool)
}

private final class VGScheduleArguments {
    let tap: (VGScheduleAction) -> Void
    let toggle: (VGScheduleAction, Bool) -> Void

    init(tap: @escaping (VGScheduleAction) -> Void, toggle: @escaping (VGScheduleAction, Bool) -> Void) {
        self.tap = tap
        self.toggle = toggle
    }
}

private struct VGScheduleEntry: ItemListNodeEntry {
    let index: Int
    let section: ItemListSectionId
    let content: VGScheduleContent

    var stableId: Int { index }
    static func <(lhs: Self, rhs: Self) -> Bool { lhs.index < rhs.index }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGScheduleArguments
        switch content {
        case let .header(title):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: title, sectionId: section)
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: section)
        case let .toggle(action, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, type: .regular, maximumNumberOfLines: 2, sectionId: section, style: .blocks, updated: { enabled in
                arguments.toggle(action, enabled)
            }, action: {
                arguments.toggle(action, !value)
            }, vgCompact: true)
        case let .link(action, title, label, chevron):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sgLabelMaximumNumberOfLines: 1, sectionId: section, style: .blocks, disclosureStyle: chevron ? .arrow : .none, action: {
                arguments.tap(action)
            }, vgCompact: true)
        }
    }
}

private func vgGhostScheduleEntries(_ schedule: VGRAMGhostSchedule, lang: String, repeatOnly: Bool) -> [VGScheduleEntry] {
    var entries: [VGScheduleEntry] = []
    func t(_ ru: String, _ en: String) -> String { vgScheduleText(lang, ru, en) }
    func add(_ section: ItemListSectionId, _ content: VGScheduleContent) {
        entries.append(VGScheduleEntry(index: entries.count, section: section, content: content))
    }
    if repeatOnly {
        add(0, .link(.allDays, t("Каждый день", "Every day"), schedule.days == VGRAMGhostSchedule.allDays ? "✓" : "", false))
        add(1, .header(t("Дни недели", "Weekdays")))
        for day in 1...7 {
            add(1, .toggle(.day(day), vgScheduleWeekday(day, lang: lang, short: false), schedule.days.contains(day)))
        }
        add(1, .footer(t("Отметь дни начала периода. Если период проходит через полночь, он заканчивается уже на следующий день. Пустой список не включает призрака.", "Select start days. Overnight periods end on the following day. An empty selection never activates ghost mode.")))
        return entries
    }

    add(0, .toggle(.enabled, t("Включить расписание", "Enable schedule"), schedule.enabled))
    add(0, .footer(vgGhostScheduleStatus(schedule, lang: lang)))
    add(1, .header(t("Местное время", "Local time")))
    add(1, .link(.start, t("Начало", "Start"), vgScheduleClockLabel(schedule.startMinute, lang: lang), true))
    add(1, .link(.end, t("Окончание", "End"), vgScheduleClockLabel(schedule.endMinute, lang: lang), true))
    add(1, .link(.repeatDays, t("Повторение", "Repeat"), vgScheduleDaysLabel(schedule.days, lang: lang), true))
    if schedule.startMinute == schedule.endMinute {
        add(1, .footer(t("Одинаковое время означает полные местные сутки с указанного часа.", "Equal times mean one complete local day from the selected time.")))
    } else if schedule.startMinute > schedule.endMinute {
        add(1, .footer(t("Через полночь: период начинается в выбранный день и заканчивается на следующий.", "Overnight: the period starts on the selected day and ends the next day.")))
    } else {
        add(1, .footer(t("Начало и окончание приходятся на один выбранный день.", "Start and end fall on the same selected day.")))
    }
    add(2, .header(t("Функции по расписанию", "Scheduled features")))
    for feature in VGRAMGhostSchedule.Feature.allCases {
        add(2, .toggle(.feature(feature), vgScheduleFeatureTitle(feature, lang: lang), schedule.features.contains(feature)))
    }
    add(2, .footer(t("Выбранные функции действуют только в указанное время. Ручные настройки сохраняются отдельно и вернутся, когда выключишь расписание.", "Selected features apply only during scheduled periods. Manual settings are preserved separately and restored when the schedule is disabled.")))
    return entries
}

private final class VGScheduleTimePicker: UIViewController {
    private let picker = UIDatePicker()
    private let initialMinute: Int
    private let lang: String
    private let heading: String
    private let completion: (Int) -> Void

    init(initialMinute: Int, lang: String, heading: String, dark: Bool, completion: @escaping (Int) -> Void) {
        self.initialMinute = initialMinute
        self.lang = lang
        self.heading = heading
        self.completion = completion
        super.init(nibName: nil, bundle: nil)
        self.overrideUserInterfaceStyle = dark ? .dark : .light
        self.modalPresentationStyle = .pageSheet
        self.preferredContentSize = CGSize(width: 390, height: 310)
        if #available(iOS 15.0, *) {
            self.sheetPresentationController?.detents = [.medium(), .large()]
            self.sheetPresentationController?.prefersGrabberVisible = true
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        view.tintColor = .label
        picker.datePickerMode = .time
        picker.locale = Locale(identifier: lang)
        picker.calendar = vgScheduleClockCalendar
        picker.timeZone = vgScheduleClockCalendar.timeZone
        if #available(iOS 14.0, *) { picker.preferredDatePickerStyle = .wheels }
        picker.minuteInterval = 1
        picker.date = vgScheduleClockDate(initialMinute)
        picker.accessibilityLabel = heading

        let cancel = VGSettingsPressButton(frame: .zero)
        cancel.layer.cornerRadius = 10
        cancel.layer.cornerCurve = .continuous
        cancel.setTitleColor(.label, for: .normal)
        cancel.setTitle(vgScheduleText(lang, "Отмена", "Cancel"), for: .normal)
        cancel.addTarget(self, action: #selector(cancelPressed), for: .touchUpInside)
        let save = VGSettingsPressButton(frame: .zero)
        save.layer.cornerRadius = 10
        save.layer.cornerCurve = .continuous
        save.setTitleColor(.label, for: .normal)
        save.setTitle(vgScheduleText(lang, "Готово", "Done"), for: .normal)
        save.titleLabel?.font = .preferredFont(forTextStyle: .headline)
        save.addTarget(self, action: #selector(savePressed), for: .touchUpInside)
        let title = UILabel()
        title.text = heading
        title.font = .preferredFont(forTextStyle: .headline)
        title.textAlignment = .center
        title.adjustsFontForContentSizeCategory = true
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let buttons = UIStackView(arrangedSubviews: [cancel, title, save])
        buttons.axis = .horizontal
        buttons.spacing = 12
        buttons.alignment = .center
        buttons.distribution = .fill
        cancel.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        save.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        let stack = UIStackView(arrangedSubviews: [buttons, picker])
        stack.axis = .vertical
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 12),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12)
        ])
    }

    @objc private func cancelPressed() { dismiss(animated: true) }
    @objc private func savePressed() {
        let minute = vgScheduleClockCalendar.component(.hour, from: picker.date) * 60 + vgScheduleClockCalendar.component(.minute, from: picker.date)
        dismiss(animated: true) { [completion] in completion(minute) }
    }
}

func vgGhostScheduleController(context: AccountContext, repeatOnly: Bool = false) -> ViewController {
    var controllerRef: (() -> ViewController?)?
    let arguments = VGScheduleArguments(tap: { action in
        guard let controller = controllerRef?() else { return }
        switch action {
        case .repeatDays:
            (controller.navigationController as? NavigationController)?.pushViewController(vgGhostScheduleController(context: context, repeatOnly: true))
        case .allDays:
            var schedule = SGSimpleSettings.shared.ghostSchedule
            if schedule.days != VGRAMGhostSchedule.allDays {
                schedule.days = VGRAMGhostSchedule.allDays
                SGSimpleSettings.shared.ghostSchedule = schedule
            }
        case .start, .end:
            let current = SGSimpleSettings.shared.ghostSchedule
            let isStart = action == .start
            let presentation = vadoGramMonochrome(context.sharedContext.currentPresentationData.with { $0 })
            let lang = presentation.strings.baseLanguageCode
            let picker = VGScheduleTimePicker(initialMinute: isStart ? current.startMinute : current.endMinute, lang: lang, heading: isStart ? vgScheduleText(lang, "Начало", "Start") : vgScheduleText(lang, "Окончание", "End"), dark: presentation.theme.overallDarkAppearance, completion: { minute in
                // Re-read so an intervening day/feature change is never lost.
                let before = SGSimpleSettings.shared.ghostSchedule
                var updated = before
                if isStart { updated.startMinute = minute } else { updated.endMinute = minute }
                if updated != before { SGSimpleSettings.shared.ghostSchedule = updated }
            })
            controller.present(picker, animated: true, completion: nil)
        default:
            break
        }
    }, toggle: { action, value in
        let before = SGSimpleSettings.shared.ghostSchedule
        var schedule = before
        switch action {
        case .enabled: schedule.enabled = value
        case let .day(day):
            if value { schedule.days.insert(day) } else { schedule.days.remove(day) }
        case let .feature(feature):
            if value { schedule.features.insert(feature) } else { schedule.features.remove(feature) }
        default: return
        }
        if schedule != before { SGSimpleSettings.shared.ghostSchedule = schedule }
    })
    let signal = combineLatest(context.sharedContext.presentationData, vgGhostScheduleRefreshSignal())
    |> map { presentation, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let presentation = vadoGramMonochrome(presentation)
        let lang = presentation.strings.baseLanguageCode
        let data = ItemListPresentationData(presentation)
        let entries = vgGhostScheduleEntries(SGSimpleSettings.shared.ghostSchedule, lang: lang, repeatOnly: repeatOnly)
        let title = repeatOnly ? vgScheduleText(lang, "Повторение", "Repeat") : vgScheduleText(lang, "Расписание", "Schedule")
        return (ItemListControllerState(presentationData: data, title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentation.strings.Common_Back)),
                (ItemListNodeState(presentationData: data, entries: entries, style: .blocks), arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    controllerRef = { [weak controller] in controller }
    return controller
}
