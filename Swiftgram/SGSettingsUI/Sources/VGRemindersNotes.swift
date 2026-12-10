import Foundation
import SGSimpleSettings
import UIKit
import UserNotifications
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext

// MARK: VGRAM — «Напоминания» and «Заметки», made like the iPhone's own Reminders and Notes apps. Both are plain UIKit
// screens in their own navigation stack (large titles, search, the bottom toolbar), opened from the ≡ menu, from the
// settings, or as tabs of the bottom bar. Everything stays on this phone (UserDefaults); nothing is sent anywhere.

// MARK: - The host: a UIKit navigation stack inside a Telegram screen

public final class VGUIKitHostController: ViewController, UINavigationControllerDelegate {
    private let root: UIViewController
    private let isTab: Bool
    private let isDark: Bool
    private var inner: UINavigationController?
    private var validLayout: ContainerViewLayout?

    public init(context: AccountContext, root: UIViewController, isTab: Bool) {
        self.root = root
        self.isTab = isTab
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.isDark = presentationData.theme.overallDarkAppearance
        super.init(navigationBarPresentationData: nil)
        self.statusBar.statusBarStyle = presentationData.theme.rootController.statusBarStyle.style
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        let navigation = UINavigationController(rootViewController: self.root)
        // MARK: VGRAM — UIKit's large titles need the safe area that Telegram's screens don't hand on, so the big title
        // is drawn by the screens themselves (`vgInstallLargeTitle`)
        navigation.navigationBar.prefersLargeTitles = false
        // MARK: VGRAM — opaque bars: UIKit then lays every screen out between the top bar and the bottom toolbar
        // itself, so nothing can lie under the buttons whatever safe area Telegram's screens hand on
        navigation.navigationBar.isTranslucent = false
        navigation.toolbar.isTranslucent = false
        navigation.overrideUserInterfaceStyle = self.isDark ? .dark : .light
        self.view.backgroundColor = self.isDark ? .black : .systemGroupedBackground
        navigation.delegate = self
        self.addChild(navigation)
        self.view.addSubview(navigation.view)
        navigation.didMove(toParent: self)
        self.inner = navigation
        self.navigationController(navigation, willShow: self.root, animated: false)
        if !self.isTab {
            let back = UIBarButtonItem(image: UIImage(systemName: "chevron.backward", withConfiguration: UIImage.SymbolConfiguration(weight: .semibold)), style: .plain, target: self, action: #selector(self.closePressed))
            if let items = self.root.navigationItem.leftBarButtonItems, !items.isEmpty {
                self.root.navigationItem.leftBarButtonItems = [back] + items
            } else {
                self.root.navigationItem.leftBarButtonItem = back
            }
        }
        if let layout = self.validLayout {
            self.applyLayout(layout)
        }
    }

    // MARK: VGRAM — the strip under the clock shows the host's own background, so it takes the colour of the screen
    // that is showing (white for a plain list, grey for grouped ones)
    public func navigationController(_ navigationController: UINavigationController, willShow viewController: UIViewController, animated: Bool) {
        let fallback: UIColor = self.isDark ? .black : .systemGroupedBackground
        let color = (viewController as? UITableViewController)?.tableView.backgroundColor ?? viewController.view.backgroundColor ?? fallback
        let resolved = color.resolvedColor(with: UITraitCollection(userInterfaceStyle: self.isDark ? .dark : .light))
        self.view.backgroundColor = self.isDark ? .black : resolved
        // MARK: VGRAM — the opaque bars take the screen's own colour and no hairline, so they look like iOS's
        let barColor: UIColor = self.isDark ? .black : resolved
        let barAppearance = UINavigationBarAppearance()
        barAppearance.configureWithOpaqueBackground()
        barAppearance.backgroundColor = barColor
        barAppearance.shadowColor = .clear
        viewController.navigationItem.standardAppearance = barAppearance
        viewController.navigationItem.scrollEdgeAppearance = barAppearance
        viewController.navigationItem.compactAppearance = barAppearance
        let toolbarAppearance = UIToolbarAppearance()
        toolbarAppearance.configureWithOpaqueBackground()
        toolbarAppearance.backgroundColor = barColor
        toolbarAppearance.shadowColor = .clear
        navigationController.toolbar.standardAppearance = toolbarAppearance
        navigationController.toolbar.scrollEdgeAppearance = toolbarAppearance
        navigationController.toolbar.compactAppearance = toolbarAppearance
        navigationController.navigationBar.isTranslucent = false
        navigationController.toolbar.isTranslucent = false
    }

    @objc private func closePressed() {
        let _ = (self.navigationController as? NavigationController)?.popViewController(animated: true)
    }

    private func applyLayout(_ layout: ContainerViewLayout) {
        guard let inner = self.inner else {
            return
        }
        // MARK: VGRAM — Telegram's screens hand UIKit no safe area (or a wrong one). So the UIKit screens get an exact
        // frame: below the status bar (unless UIKit already places its bar below it) and above the home indicator or
        // Telegram's tab bar, which used to cover the bottom toolbar with its «+». The bars are opaque, so UIKit puts
        // the content between them.
        let top = max(layout.statusBarHeight ?? 0.0, layout.safeInsets.top)
        let bottom = max(layout.intrinsicInsets.bottom, layout.safeInsets.bottom)
        let height = layout.size.height
        inner.additionalSafeAreaInsets = .zero
        inner.view.frame = CGRect(x: 0.0, y: 0.0, width: layout.size.width, height: max(0.0, height - bottom))
        inner.view.setNeedsLayout()
        inner.view.layoutIfNeeded()
        let known = inner.view.safeAreaInsets
        var offset: CGFloat = 0.0
        if known.top + 1.0 < top {
            offset = top
        }
        inner.view.frame = CGRect(x: 0.0, y: offset, width: layout.size.width, height: max(0.0, height - offset - bottom))
        inner.view.setNeedsLayout()
        inner.view.layoutIfNeeded()
        let moved = inner.view.safeAreaInsets
        inner.additionalSafeAreaInsets = UIEdgeInsets(
            top: 0.0,
            left: max(0.0, layout.safeInsets.left - moved.left),
            bottom: 0.0,
            right: max(0.0, layout.safeInsets.right - moved.right)
        )
    }

    override public func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        if let layout = self.validLayout {
            self.applyLayout(layout)
        }
    }

    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.validLayout = layout
        self.applyLayout(layout)
    }
}

// MARK: VGRAM — the screens speak Telegram's language (Russian when Telegram is in Russian), not the phone's
private var vgLanguageRu: Bool?

private func vgSetLanguage(context: AccountContext) {
    let ru = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.hasPrefix("ru")
    vgLanguageRu = ru
    UserDefaults.standard.set(ru, forKey: "vadogram.langRu")
}

private func vgRu() -> Bool {
    if let vgLanguageRu {
        return vgLanguageRu
    }
    return Locale.preferredLanguages.contains(where: { $0.hasPrefix("ru") }) || Locale.current.identifier.hasPrefix("ru")
}

extension UIViewController {
    /// Side margins like the iPhone's own Reminders and Notes: the hosted screens got none, so cards and rows ran edge to edge
    func vgFixMargins() {
        self.viewRespectsSystemMinimumLayoutMargins = false
        let side: CGFloat = UIScreen.main.bounds.width >= 390.0 ? 20.0 : 16.0
        self.view.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8.0, leading: side, bottom: 8.0, trailing: side)
        self.view.insetsLayoutMarginsFromSafeArea = true
    }
}

/// «Изменить» / «Готово» in place of the system Edit button, which follows the phone's language
private final class VGEditButton {
    static func make(for controller: UIViewController, action: Selector) -> UIBarButtonItem {
        return UIBarButtonItem(title: vgRu() ? "Изменить" : "Edit", style: .plain, target: controller, action: action)
    }

    static func update(_ item: UIBarButtonItem?, editing: Bool) {
        item?.title = editing ? (vgRu() ? "Готово" : "Done") : (vgRu() ? "Изменить" : "Edit")
        item?.style = editing ? .done : .plain
    }
}

private func vgColor(_ rgb: UInt32) -> UIColor {
    return UIColor(red: CGFloat((rgb >> 16) & 0xff) / 255.0, green: CGFloat((rgb >> 8) & 0xff) / 255.0, blue: CGFloat(rgb & 0xff) / 255.0, alpha: 1.0)
}

private func vgSymbol(_ name: String, size: CGFloat = 17.0, weight: UIImage.SymbolWeight = .regular) -> UIImage? {
    return UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: weight))
}

private func vgCircleIcon(_ symbol: String, color: UIColor, side: CGFloat = 30.0, glyph: CGFloat = 14.0) -> UIImage {
    let image = vgSymbol(symbol, size: glyph, weight: .bold)
    return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
        color.setFill()
        UIBezierPath(ovalIn: CGRect(x: 0.0, y: 0.0, width: side, height: side)).fill()
        if let image {
            let size = image.size
            image.withTintColor(.white, renderingMode: .alwaysOriginal).draw(in: CGRect(x: (side - size.width) / 2.0, y: (side - size.height) / 2.0, width: size.width, height: size.height))
        }
    }
}

private func vgTopHost() -> UIViewController? {
    let keyWindow = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first(where: { $0.isKeyWindow })
    var host = keyWindow?.rootViewController
    while let presented = host?.presentedViewController {
        host = presented
    }
    return host
}

private func vgShare(_ items: [Any], from controller: UIViewController, item: UIBarButtonItem?) {
    let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
    if let popover = activity.popoverPresentationController {
        if let item {
            popover.barButtonItem = item
        } else {
            popover.sourceView = controller.view
            popover.sourceRect = CGRect(x: controller.view.bounds.midX, y: controller.view.bounds.midY, width: 1.0, height: 1.0)
        }
    }
    controller.present(activity, animated: true)
}

// MARK: - Reminders: the data (the same store the old «Заметки» list used, so nothing is lost)

private let vgReminderColors: [UInt32] = [0x007aff, 0xff9500, 0x34c759, 0xaf52de, 0xff2d55, 0x30b0c7, 0xffcc00, 0x5856d6, 0xa2845e]

func vgReminderListColor(_ name: String) -> UIColor {
    if let stored = (UserDefaults.standard.dictionary(forKey: "vadogram.notes.sectionColors") as? [String: Int])?[name], stored >= 0, stored < vgReminderColors.count {
        return vgColor(vgReminderColors[stored])
    }
    var seed: UInt32 = 5381
    for scalar in name.unicodeScalars {
        seed = (seed &* 33) &+ scalar.value
    }
    return vgColor(vgReminderColors[Int(seed % UInt32(vgReminderColors.count))])
}

private func vgSetReminderListColor(_ name: String, index: Int) {
    var all = (UserDefaults.standard.dictionary(forKey: "vadogram.notes.sectionColors") as? [String: Int]) ?? [:]
    all[name] = index
    UserDefaults.standard.set(all, forKey: "vadogram.notes.sectionColors")
}

private enum VGReminderFilter: Equatable {
    case today
    case scheduled
    case all
    case flagged
    case completed
    case list(String)
    case search(String)

    func title(ru: Bool) -> String {
        switch self {
        case .today:
            return ru ? "Сегодня" : "Today"
        case .scheduled:
            return ru ? "Запланировано" : "Scheduled"
        case .all:
            return ru ? "Все" : "All"
        case .flagged:
            return ru ? "С флажком" : "Flagged"
        case .completed:
            return ru ? "Завершено" : "Completed"
        case let .list(name):
            return name
        case .search:
            return ru ? "Поиск" : "Search"
        }
    }

    var color: UIColor {
        switch self {
        case .today:
            return .systemBlue
        case .scheduled:
            return .systemRed
        case .all:
            return UIColor(white: 0.35, alpha: 1.0)
        case .flagged:
            return .systemOrange
        case .completed:
            return .systemGray
        case let .list(name):
            return vgReminderListColor(name)
        case .search:
            return .systemBlue
        }
    }

    var symbol: String {
        switch self {
        case .today:
            return "calendar"
        case .scheduled:
            return "calendar.badge.clock"
        case .all:
            return "tray.fill"
        case .flagged:
            return "flag.fill"
        case .completed:
            return "checkmark"
        case .list, .search:
            return "list.bullet"
        }
    }

    var showsCompletedByDefault: Bool {
        if case .completed = self {
            return true
        }
        return false
    }

    func matches(_ note: VGNote) -> Bool {
        switch self {
        case .today:
            guard let due = note.due, !note.done else {
                return false
            }
            return Calendar.current.isDateInToday(Date(timeIntervalSince1970: due)) || due < Date().timeIntervalSince1970
        case .scheduled:
            return note.due != nil
        case .all:
            return true
        case .flagged:
            return note.flagged == true
        case .completed:
            return note.done
        case let .list(name):
            return note.section == name
        case let .search(query):
            let query = query.trimmingCharacters(in: .whitespaces).lowercased()
            return !query.isEmpty && (note.text.lowercased().contains(query) || (note.notes ?? "").lowercased().contains(query))
        }
    }
}

private func vgReminderDueText(_ note: VGNote, ru: Bool) -> String? {
    guard let due = note.due else {
        return nil
    }
    let date = Date(timeIntervalSince1970: due)
    let calendar = Calendar.current
    let time = DateFormatter()
    time.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
    time.timeStyle = .short
    time.dateStyle = .none
    let day: String
    if calendar.isDateInToday(date) {
        day = ru ? "Сегодня" : "Today"
    } else if calendar.isDateInTomorrow(date) {
        day = ru ? "Завтра" : "Tomorrow"
    } else if calendar.isDateInYesterday(date) {
        day = ru ? "Вчера" : "Yesterday"
    } else {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
        formatter.dateFormat = calendar.isDate(date, equalTo: Date(), toGranularity: .year) ? "d MMMM" : "dd.MM.yyyy"
        day = formatter.string(from: date)
    }
    if note.hasTime == false {
        return day
    }
    return day + ", " + time.string(from: date)
}

// MARK: - Reminders: the home screen

private final class VGSmartListCard: UIControl {
    let iconView = UIImageView()
    let countLabel = UILabel()
    let titleLabel = UILabel()

    init(filter: VGReminderFilter, ru: Bool) {
        super.init(frame: .zero)
        self.backgroundColor = .secondarySystemGroupedBackground
        self.layer.cornerRadius = 12.0
        self.layer.cornerCurve = .continuous
        self.iconView.image = vgCircleIcon(filter.symbol, color: filter.color, side: 32.0, glyph: 15.0)
        self.countLabel.font = .systemFont(ofSize: 28.0, weight: .bold)
        self.countLabel.textAlignment = .right
        self.titleLabel.font = .systemFont(ofSize: 16.0, weight: .semibold)
        self.titleLabel.textColor = .secondaryLabel
        self.titleLabel.text = filter.title(ru: ru)
        for view in [self.iconView, self.countLabel, self.titleLabel] as [UIView] {
            view.isUserInteractionEnabled = false
            self.addSubview(view)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isHighlighted: Bool {
        didSet {
            self.alpha = self.isHighlighted ? 0.6 : 1.0
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = self.bounds.size
        self.iconView.frame = CGRect(x: 10.0, y: 10.0, width: 32.0, height: 32.0)
        self.countLabel.frame = CGRect(x: 48.0, y: 8.0, width: size.width - 58.0, height: 34.0)
        self.titleLabel.frame = CGRect(x: 12.0, y: size.height - 30.0, width: size.width - 20.0, height: 22.0)
    }
}

final class VGRemindersHomeController: UITableViewController, UISearchResultsUpdating {
    private var vgLargeTitle: UILabel?

    @objc private func vgEditPressed() {
        self.setEditing(!self.isEditing, animated: true)
        VGEditButton.update(self.navigationItem.rightBarButtonItem, editing: self.isEditing)
    }
    private let ru = vgRu()
    private let filters: [VGReminderFilter] = [.today, .scheduled, .all, .flagged, .completed]
    private var cards: [VGSmartListCard] = []
    private let header = UIView()
    private var observer: NSObjectProtocol?
    private var results: VGReminderListController?

    init() {
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let observer = self.observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.vgFixMargins()
        self.title = self.ru ? "Напоминания" : "Reminders"
        self.navigationItem.largeTitleDisplayMode = .never
        self.vgLargeTitle = self.vgInstallLargeTitle(self.title ?? "", inHeader: self.header)
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "list")
        let results = VGReminderListController(filter: .search(""))
        self.results = results
        let search = UISearchController(searchResultsController: results)
        search.searchResultsUpdater = self
        search.searchBar.placeholder = self.ru ? "Поиск" : "Search"
        self.navigationItem.searchController = search
        self.navigationItem.hidesSearchBarWhenScrolling = false
        self.definesPresentationContext = true
        // MARK: VGRAM — «+» at the top too, so a new reminder is always one tap away
        self.navigationItem.rightBarButtonItems = [
            VGEditButton.make(for: self, action: #selector(self.vgEditPressed)),
            UIBarButtonItem(image: vgSymbol("plus", size: 18.0, weight: .semibold), style: .plain, target: self, action: #selector(self.newReminderPressed))
        ]
        for filter in self.filters {
            let card = VGSmartListCard(filter: filter, ru: self.ru)
            card.addTarget(self, action: #selector(self.cardPressed(_:)), for: .touchUpInside)
            self.cards.append(card)
            self.header.addSubview(card)
        }
        self.tableView.tableHeaderView = self.header
        self.observer = NotificationCenter.default.addObserver(forName: VGNotesStore.changed, object: nil, queue: .main, using: { [weak self] _ in
            self?.reload()
        })
        self.reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.navigationController?.setToolbarHidden(false, animated: animated)
        let add = UIButton(type: .system)
        add.setImage(vgSymbol("plus.circle.fill", size: 20.0, weight: .semibold), for: .normal)
        add.setTitle("  " + (self.ru ? "Напоминание" : "New Reminder"), for: .normal)
        add.titleLabel?.font = .systemFont(ofSize: 17.0, weight: .semibold)
        add.addTarget(self, action: #selector(self.newReminderPressed), for: .touchUpInside)
        self.toolbarItems = [
            UIBarButtonItem(customView: add),
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(title: self.ru ? "Добавить список" : "Add List", style: .plain, target: self, action: #selector(self.addListPressed))
        ]
        self.reload()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = self.tableView.bounds.width
        let side = max(16.0, self.tableView.layoutMargins.left)
        let spacing: CGFloat = 12.0
        let cardWidth = floor((width - side * 2.0 - spacing) / 2.0)
        let cardHeight: CGFloat = 82.0
        var y: CGFloat = 8.0
        if let vgLargeTitle = self.vgLargeTitle {
            vgLargeTitle.frame = CGRect(x: side, y: 16.0, width: width - side * 2.0, height: 44.0)
            y = 70.0
        }
        for (i, card) in self.cards.enumerated() {
            let column = i % 2
            if column == 0 && i > 0 {
                y += cardHeight + spacing
            }
            let isLastAlone = i == self.cards.count - 1 && self.cards.count % 2 == 1
            card.frame = CGRect(x: side + CGFloat(column) * (cardWidth + spacing), y: y, width: isLastAlone ? width - side * 2.0 : cardWidth, height: cardHeight)
        }
        let height = y + cardHeight + 4.0
        if abs(self.header.frame.height - height) > 0.5 || abs(self.header.frame.width - width) > 0.5 {
            self.header.frame = CGRect(x: 0.0, y: 0.0, width: width, height: height)
            self.tableView.tableHeaderView = self.header
        }
    }

    private func reload() {
        let notes = VGNotesStore.notes
        for (i, filter) in self.filters.enumerated() where i < self.cards.count {
            let count = notes.filter { filter.matches($0) && (filter.showsCompletedByDefault || !$0.done) }.count
            self.cards[i].countLabel.text = "\(count)"
        }
        self.tableView.reloadData()
    }

    @objc private func cardPressed(_ card: VGSmartListCard) {
        guard let index = self.cards.firstIndex(of: card) else {
            return
        }
        self.navigationController?.pushViewController(VGReminderListController(filter: self.filters[index]), animated: true)
    }

    @objc private func newReminderPressed() {
        let list = VGNotesStore.sections.first ?? VGNotesStore.defaultSection
        let controller = VGReminderListController(filter: .list(list))
        controller.startsWithNewReminder = true
        self.navigationController?.pushViewController(controller, animated: true)
    }

    @objc private func addListPressed() {
        let alert = UIAlertController(title: self.ru ? "Новый список" : "New List", message: nil, preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = self.ru ? "Название списка" : "List Name"
            field.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: self.ru ? "Отменить" : "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: self.ru ? "Готово" : "Done", style: .default, handler: { [weak alert] _ in
            let name = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty || VGNotesStore.sections.contains(name) {
                return
            }
            vgSetReminderListColor(name, index: VGNotesStore.sections.count % vgReminderColors.count)
            VGNotesStore.sections = VGNotesStore.sections + [name]
        }))
        self.present(alert, animated: true)
    }

    func updateSearchResults(for searchController: UISearchController) {
        self.results?.filter = .search(searchController.searchBar.text ?? "")
        self.results?.reload()
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return 1
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return self.ru ? "Мои списки" : "My Lists"
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return VGNotesStore.sections.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: "list")
        let sections = VGNotesStore.sections
        guard indexPath.row < sections.count else {
            return cell
        }
        let name = sections[indexPath.row]
        var content = cell.defaultContentConfiguration()
        content.text = name
        content.image = vgCircleIcon("list.bullet", color: vgReminderListColor(name))
        content.secondaryText = "\(VGNotesStore.notes.filter { $0.section == name && !$0.done }.count)"
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let sections = VGNotesStore.sections
        guard indexPath.row < sections.count else {
            return
        }
        self.navigationController?.pushViewController(VGReminderListController(filter: .list(sections[indexPath.row])), animated: true)
    }

    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        return true
    }

    override func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        var sections = VGNotesStore.sections
        guard sourceIndexPath.row < sections.count else {
            return
        }
        let moved = sections.remove(at: sourceIndexPath.row)
        sections.insert(moved, at: min(destinationIndexPath.row, sections.count))
        VGNotesStore.sections = sections
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let sections = VGNotesStore.sections
        guard indexPath.row < sections.count else {
            return nil
        }
        let name = sections[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: self.ru ? "Удалить" : "Delete", handler: { [weak self] _, _, done in
            guard let self else {
                done(false)
                return
            }
            let alert = UIAlertController(title: self.ru ? "Удалить «\(name)»?" : "Delete \"\(name)\"?", message: self.ru ? "Все напоминания этого списка будут удалены." : "All reminders in this list will be deleted.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: self.ru ? "Отменить" : "Cancel", style: .cancel, handler: { _ in done(false) }))
            alert.addAction(UIAlertAction(title: self.ru ? "Удалить" : "Delete", style: .destructive, handler: { _ in
                VGNotesStore.removeSection(name)
                done(true)
            }))
            self.present(alert, animated: true)
        })
        let info = UIContextualAction(style: .normal, title: self.ru ? "Цвет" : "Colour", handler: { [weak self] _, _, done in
            guard let self else {
                done(false)
                return
            }
            let sheet = UIAlertController(title: name, message: nil, preferredStyle: .actionSheet)
            let names = self.ru ? ["Синий", "Оранжевый", "Зелёный", "Фиолетовый", "Розовый", "Бирюзовый", "Жёлтый", "Индиго", "Коричневый"] : ["Blue", "Orange", "Green", "Purple", "Pink", "Teal", "Yellow", "Indigo", "Brown"]
            for (index, title) in names.enumerated() {
                sheet.addAction(UIAlertAction(title: title, style: .default, handler: { _ in
                    vgSetReminderListColor(name, index: index)
                    NotificationCenter.default.post(name: VGNotesStore.changed, object: nil)
                }))
            }
            sheet.addAction(UIAlertAction(title: self.ru ? "Отменить" : "Cancel", style: .cancel))
            sheet.popoverPresentationController?.sourceView = tableView.cellForRow(at: indexPath)
            self.present(sheet, animated: true)
            done(true)
        })
        info.backgroundColor = .systemGray
        return UISwipeActionsConfiguration(actions: [delete, info])
    }
}

// MARK: - Reminders: one list

private final class VGReminderCell: UITableViewCell, UITextFieldDelegate {
    let circle = UIButton(type: .custom)
    let field = UITextField()
    let dueLabel = UILabel()
    let flagView = UIImageView()
    let infoButton = UIButton(type: .detailDisclosure)
    var toggled: (() -> Void)?
    var committed: ((String) -> Void)?
    var returned: (() -> Void)?
    var info: (() -> Void)?

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        self.selectionStyle = .none
        self.circle.addTarget(self, action: #selector(self.circlePressed), for: .touchUpInside)
        self.field.font = .systemFont(ofSize: 17.0)
        self.field.returnKeyType = .next
        self.field.delegate = self
        self.dueLabel.font = .systemFont(ofSize: 15.0)
        self.flagView.image = vgSymbol("flag.fill", size: 14.0)
        self.flagView.tintColor = .systemOrange
        self.flagView.contentMode = .center
        self.infoButton.addTarget(self, action: #selector(self.infoPressed), for: .touchUpInside)
        self.infoButton.isHidden = true
        for view in [self.circle, self.field, self.dueLabel, self.flagView, self.infoButton] as [UIView] {
            self.contentView.addSubview(view)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(note: VGNote, color: UIColor, ru: Bool) {
        let done = note.done
        let image = done ? vgSymbol("largecircle.fill.circle", size: 22.0) : vgSymbol("circle", size: 22.0, weight: .light)
        self.circle.setImage(image, for: .normal)
        self.circle.tintColor = done ? color : .tertiaryLabel
        self.field.text = note.text
        self.field.textColor = done ? .secondaryLabel : .label
        var due = vgReminderDueText(note, ru: ru) ?? ""
        if note.priority ?? 0 > 0 {
            due = String(repeating: "!", count: note.priority ?? 0) + (due.isEmpty ? "" : "  " + due)
        }
        self.dueLabel.text = due
        if let value = note.due, value < Date().timeIntervalSince1970, !done {
            self.dueLabel.textColor = .systemRed
        } else {
            self.dueLabel.textColor = .secondaryLabel
        }
        self.flagView.isHidden = note.flagged != true
        self.setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = self.contentView.bounds.size
        let hasDue = !(self.dueLabel.text ?? "").isEmpty
        self.circle.frame = CGRect(x: 10.0, y: 6.0, width: 34.0, height: 34.0)
        let right: CGFloat = self.infoButton.isHidden ? (self.flagView.isHidden ? 12.0 : 34.0) : 44.0
        self.field.frame = CGRect(x: 50.0, y: hasDue ? 8.0 : (size.height - 28.0) / 2.0, width: size.width - 50.0 - right, height: 28.0)
        self.dueLabel.frame = CGRect(x: 50.0, y: 34.0, width: size.width - 62.0, height: 20.0)
        self.dueLabel.isHidden = !hasDue
        self.flagView.frame = CGRect(x: size.width - 32.0, y: 10.0, width: 22.0, height: 22.0)
        self.infoButton.frame = CGRect(x: size.width - 42.0, y: (size.height - 32.0) / 2.0, width: 32.0, height: 32.0)
    }

    @objc private func circlePressed() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        self.toggled?()
    }

    @objc private func infoPressed() {
        self.info?()
    }

    func textFieldDidBeginEditing(_ textField: UITextField) {
        self.infoButton.isHidden = false
        self.setNeedsLayout()
    }

    func textFieldDidEndEditing(_ textField: UITextField) {
        self.infoButton.isHidden = true
        self.setNeedsLayout()
        self.committed?(textField.text ?? "")
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        self.returned?()
        return false
    }
}

private final class VGReminderListController: UITableViewController {
    private let ru = vgRu()
    var filter: VGReminderFilter
    var startsWithNewReminder = false
    private var showCompleted: Bool
    private var items: [VGNote] = []
    private var observer: NSObjectProtocol?
    private var editingId: String?
    private var suppressReload = false

    init(filter: VGReminderFilter) {
        self.filter = filter
        self.showCompleted = filter.showsCompletedByDefault
        super.init(style: .plain)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let observer = self.observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private var listName: String {
        if case let .list(name) = self.filter {
            return name
        }
        return VGNotesStore.sections.first ?? VGNotesStore.defaultSection
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.vgFixMargins()
        self.title = self.filter.title(ru: self.ru)
        self.navigationItem.largeTitleDisplayMode = .never
        let _ = self.vgInstallLargeTitle(self.title ?? "", inHeader: nil)
        self.tableView.register(VGReminderCell.self, forCellReuseIdentifier: "reminder")
        self.tableView.rowHeight = UITableView.automaticDimension
        self.tableView.estimatedRowHeight = 60.0
        self.tableView.keyboardDismissMode = .interactive
        self.tableView.tableFooterView = UIView()
        let tap = UITapGestureRecognizer(target: self, action: #selector(self.emptyAreaTapped(_:)))
        tap.cancelsTouchesInView = false
        self.tableView.addGestureRecognizer(tap)
        self.observer = NotificationCenter.default.addObserver(forName: VGNotesStore.changed, object: nil, queue: .main, using: { [weak self] _ in
            guard let self, !self.suppressReload else {
                return
            }
            self.reload()
        })
        self.updateMenu()
        self.reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        let color = self.filter.color
        self.navigationController?.navigationBar.largeTitleTextAttributes = [.foregroundColor: color]
        if case .search = self.filter {
            return
        }
        self.navigationController?.setToolbarHidden(false, animated: animated)
        if case .completed = self.filter {
            self.toolbarItems = []
        } else {
            let add = UIButton(type: .system)
            add.tintColor = color
            add.setImage(vgSymbol("plus.circle.fill", size: 20.0, weight: .semibold), for: .normal)
            add.setTitle("  " + (self.ru ? "Напоминание" : "New Reminder"), for: .normal)
            add.titleLabel?.font = .systemFont(ofSize: 17.0, weight: .semibold)
            add.addTarget(self, action: #selector(self.addPressed), for: .touchUpInside)
            self.toolbarItems = [UIBarButtonItem(customView: add), UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)]
        }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if self.startsWithNewReminder {
            self.startsWithNewReminder = false
            self.addPressed()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.view.endEditing(true)
        self.navigationController?.navigationBar.largeTitleTextAttributes = nil
    }

    private func updateMenu() {
        if case .search = self.filter {
            return
        }
        var actions: [UIAction] = []
        actions.append(UIAction(title: self.showCompleted ? (self.ru ? "Скрыть завершённые" : "Hide Completed") : (self.ru ? "Показать завершённые" : "Show Completed"), image: vgSymbol(self.showCompleted ? "eye.slash" : "eye"), handler: { [weak self] _ in
            guard let self else {
                return
            }
            self.showCompleted = !self.showCompleted
            self.updateMenu()
            self.reload()
        }))
        actions.append(UIAction(title: self.ru ? "Поделиться" : "Share", image: vgSymbol("square.and.arrow.up"), handler: { [weak self] _ in
            guard let self else {
                return
            }
            let text = ([self.filter.title(ru: self.ru)] + self.items.map { ($0.done ? "☑ " : "☐ ") + $0.text }).joined(separator: "\n")
            vgShare([text], from: self, item: self.navigationItem.rightBarButtonItem)
        }))
        if case .completed = self.filter {
            actions.append(UIAction(title: self.ru ? "Очистить завершённые" : "Clear Completed", image: vgSymbol("trash"), attributes: .destructive, handler: { _ in
                for note in VGNotesStore.notes where note.done {
                    VGNotesStore.remove(id: note.id)
                }
            }))
        }
        let menuItem = UIBarButtonItem(title: nil, image: vgSymbol("ellipsis.circle"), primaryAction: nil, menu: UIMenu(children: actions))
        if case .completed = self.filter {
            self.navigationItem.rightBarButtonItems = [menuItem]
        } else {
            // MARK: VGRAM — «+» at the top too, so a new reminder is always one tap away
            self.navigationItem.rightBarButtonItems = [menuItem, UIBarButtonItem(image: vgSymbol("plus", size: 18.0, weight: .semibold), style: .plain, target: self, action: #selector(self.addPressed))]
        }
    }

    func reload() {
        var notes = VGNotesStore.notes.filter { self.filter.matches($0) }
        if !self.showCompleted {
            notes = notes.filter { !$0.done || $0.id == self.editingId }
        }
        notes.sort(by: { lhs, rhs in
            if lhs.done != rhs.done {
                return !lhs.done
            }
            switch self.filter {
            case .today, .scheduled:
                return (lhs.due ?? .greatestFiniteMagnitude) < (rhs.due ?? .greatestFiniteMagnitude)
            default:
                return lhs.created < rhs.created
            }
        })
        self.items = notes
        if self.isViewLoaded {
            self.tableView.reloadData()
            self.updateEmpty()
        }
    }

    private func updateEmpty() {
        if self.items.isEmpty {
            let label = UILabel()
            label.text = self.ru ? "Нет напоминаний" : "No Reminders"
            label.textColor = .tertiaryLabel
            label.font = .systemFont(ofSize: 20.0, weight: .semibold)
            label.textAlignment = .center
            self.tableView.backgroundView = label
        } else {
            self.tableView.backgroundView = nil
        }
    }

    @objc private func emptyAreaTapped(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: self.tableView)
        if self.tableView.indexPathForRow(at: point) == nil {
            if self.tableView.isEditing || self.view.window?.firstResponder() != nil {
                self.view.endEditing(true)
            } else if case .completed = self.filter {
            } else if case .search = self.filter {
            } else {
                self.addPressed()
            }
        }
    }

    @objc private func addPressed() {
        self.view.endEditing(true)
        var note = VGNote(id: UUID().uuidString, section: self.listName, text: "", due: nil, done: false, created: Date().timeIntervalSince1970)
        switch self.filter {
        case .today, .scheduled:
            let start = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970 + 9 * 3600
            note.due = max(start, Date().timeIntervalSince1970 + 3600)
            note.hasTime = false
        case .flagged:
            note.flagged = true
        default:
            break
        }
        self.editingId = note.id
        self.suppressReload = true
        VGNotesStore.save(note)
        self.suppressReload = false
        self.reload()
        if let index = self.items.firstIndex(where: { $0.id == note.id }) {
            let indexPath = IndexPath(row: index, section: 0)
            self.tableView.scrollToRow(at: indexPath, at: .middle, animated: false)
            DispatchQueue.main.async {
                (self.tableView.cellForRow(at: indexPath) as? VGReminderCell)?.field.becomeFirstResponder()
            }
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.items.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "reminder", for: indexPath) as! VGReminderCell
        guard indexPath.row < self.items.count else {
            return cell
        }
        let note = self.items[indexPath.row]
        cell.configure(note: note, color: vgReminderListColor(note.section), ru: self.ru)
        let id = note.id
        cell.toggled = { [weak self] in
            guard var current = VGNotesStore.notes.first(where: { $0.id == id }) else {
                return
            }
            current.done = !current.done
            current.completedAt = current.done ? Date().timeIntervalSince1970 : nil
            self?.suppressReload = true
            VGNotesStore.save(current)
            self?.suppressReload = false
            if let self, let index = self.items.firstIndex(where: { $0.id == id }) {
                self.items[index] = current
                (self.tableView.cellForRow(at: IndexPath(row: index, section: 0)) as? VGReminderCell)?.configure(note: current, color: vgReminderListColor(current.section), ru: self.ru)
            }
            // Like Reminders: a ticked reminder stays a moment, then leaves the list
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2, execute: { [weak self] in
                self?.reload()
            })
        }
        cell.committed = { [weak self] text in
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard var current = VGNotesStore.notes.first(where: { $0.id == id }) else {
                return
            }
            if self?.editingId == id {
                self?.editingId = nil
            }
            if trimmed.isEmpty {
                VGNotesStore.remove(id: id)
                return
            }
            if current.text != trimmed {
                current.text = trimmed
                VGNotesStore.save(current)
            } else {
                self?.reload()
            }
        }
        cell.returned = { [weak self] in
            self?.addPressed()
        }
        cell.info = { [weak self] in
            guard let self, let current = VGNotesStore.notes.first(where: { $0.id == id }) else {
                return
            }
            self.openDetails(current)
        }
        return cell
    }

    private func openDetails(_ note: VGNote) {
        self.view.endEditing(true)
        let latest = VGNotesStore.notes.first(where: { $0.id == note.id }) ?? note
        let details = VGReminderDetailController(note: latest)
        self.present(UINavigationController(rootViewController: details), animated: true)
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        (tableView.cellForRow(at: indexPath) as? VGReminderCell)?.field.becomeFirstResponder()
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.row < self.items.count else {
            return nil
        }
        let note = self.items[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: self.ru ? "Удалить" : "Delete", handler: { _, _, done in
            VGNotesStore.remove(id: note.id)
            done(true)
        })
        let flag = UIContextualAction(style: .normal, title: note.flagged == true ? (self.ru ? "Снять флажок" : "Unflag") : (self.ru ? "Флажок" : "Flag"), handler: { _, _, done in
            var current = note
            current.flagged = !(note.flagged ?? false)
            VGNotesStore.save(current)
            done(true)
        })
        flag.backgroundColor = .systemOrange
        let details = UIContextualAction(style: .normal, title: self.ru ? "Подробнее" : "Details", handler: { [weak self] _, _, done in
            self?.openDetails(note)
            done(true)
        })
        details.backgroundColor = .systemGray
        return UISwipeActionsConfiguration(actions: [delete, flag, details])
    }
}

private extension UIView {
    func firstResponder() -> UIView? {
        if self.isFirstResponder {
            return self
        }
        for view in self.subviews {
            if let found = view.firstResponder() {
                return found
            }
        }
        return nil
    }
}

// MARK: - Reminders: details (date, time, flag, priority, list, notes)

private final class VGReminderDetailController: UITableViewController, UITextViewDelegate {
    private let ru = vgRu()
    private var note: VGNote
    private let titleField = UITextField()
    private let notesView = UITextView()
    private let datePicker = UIDatePicker()
    private let timePicker = UIDatePicker()

    init(note: VGNote) {
        self.note = note
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.vgFixMargins()
        self.title = self.ru ? "Подробнее" : "Details"
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(title: self.ru ? "Отменить" : "Cancel", style: .plain, target: self, action: #selector(self.cancelPressed))
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: self.ru ? "Готово" : "Done", style: .done, target: self, action: #selector(self.donePressed))
        self.titleField.text = self.note.text
        self.titleField.placeholder = self.ru ? "Название" : "Title"
        self.titleField.font = .systemFont(ofSize: 17.0)
        self.notesView.text = self.note.notes ?? ""
        self.notesView.font = .systemFont(ofSize: 17.0)
        self.notesView.backgroundColor = .clear
        self.notesView.isScrollEnabled = false
        self.notesView.delegate = self
        self.notesView.textContainerInset = UIEdgeInsets(top: 8.0, left: -4.0, bottom: 8.0, right: 0.0)
        self.datePicker.datePickerMode = .date
        self.datePicker.preferredDatePickerStyle = .inline
        self.timePicker.datePickerMode = .time
        self.timePicker.preferredDatePickerStyle = .wheels
        let due = self.note.due.map { Date(timeIntervalSince1970: $0) } ?? Date()
        self.datePicker.date = due
        self.timePicker.date = due
        self.datePicker.addTarget(self, action: #selector(self.dateChanged), for: .valueChanged)
        self.timePicker.addTarget(self, action: #selector(self.dateChanged), for: .valueChanged)
    }

    @objc private func cancelPressed() {
        self.dismiss(animated: true)
    }

    @objc private func donePressed() {
        let text = (self.titleField.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            self.note.text = text
        }
        let notes = self.notesView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.note.notes = notes.isEmpty ? nil : notes
        VGNotesStore.save(self.note)
        self.dismiss(animated: true)
    }

    @objc private func dateChanged() {
        let calendar = Calendar.current
        var components = calendar.dateComponents([.year, .month, .day], from: self.datePicker.date)
        if self.note.hasTime != false {
            let time = calendar.dateComponents([.hour, .minute], from: self.timePicker.date)
            components.hour = time.hour
            components.minute = time.minute
        } else {
            components.hour = 9
            components.minute = 0
        }
        self.note.due = calendar.date(from: components)?.timeIntervalSince1970
    }

    func textViewDidChange(_ textView: UITextView) {
        self.tableView.beginUpdates()
        self.tableView.endUpdates()
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return 4
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0:
            return 2
        case 1:
            var count = 2
            if self.note.due != nil {
                count += 1
                if self.note.hasTime != false {
                    count += 1
                }
            }
            return count
        case 2:
            return 1
        default:
            return 2
        }
    }

    private func switchCell(_ title: String, symbol: String, color: UIColor, isOn: Bool, action: Selector) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var content = cell.defaultContentConfiguration()
        content.text = title
        content.image = vgCircleIcon(symbol, color: color, side: 30.0, glyph: 14.0)
        cell.contentConfiguration = content
        let control = UISwitch()
        control.isOn = isOn
        control.addTarget(self, action: action, for: .valueChanged)
        cell.accessoryView = control
        cell.selectionStyle = .none
        return cell
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        switch (indexPath.section, indexPath.row) {
        case (0, 0):
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.selectionStyle = .none
            self.titleField.frame = cell.contentView.bounds.insetBy(dx: 16.0, dy: 0.0)
            self.titleField.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cell.contentView.addSubview(self.titleField)
            return cell
        case (0, 1):
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.selectionStyle = .none
            self.notesView.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(self.notesView)
            NSLayoutConstraint.activate([
                self.notesView.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 16.0),
                self.notesView.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -16.0),
                self.notesView.topAnchor.constraint(equalTo: cell.contentView.topAnchor),
                self.notesView.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor),
                self.notesView.heightAnchor.constraint(greaterThanOrEqualToConstant: 88.0)
            ])
            if self.notesView.text.isEmpty {
                self.notesView.text = ""
            }
            return cell
        case (1, 0):
            let cell = self.switchCell(self.ru ? "Дата" : "Date", symbol: "calendar", color: .systemRed, isOn: self.note.due != nil, action: #selector(self.dateSwitched(_:)))
            if let text = self.note.due != nil ? vgReminderDueText(self.note, ru: self.ru) : nil {
                var content = cell.defaultContentConfiguration()
                content.text = self.ru ? "Дата" : "Date"
                content.secondaryText = text
                content.secondaryTextProperties.color = .systemBlue
                content.image = vgCircleIcon("calendar", color: .systemRed, side: 30.0, glyph: 14.0)
                cell.contentConfiguration = content
            }
            return cell
        case (1, 1) where self.note.due != nil:
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.selectionStyle = .none
            self.datePicker.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(self.datePicker)
            NSLayoutConstraint.activate([
                self.datePicker.leadingAnchor.constraint(equalTo: cell.contentView.leadingAnchor, constant: 8.0),
                self.datePicker.trailingAnchor.constraint(equalTo: cell.contentView.trailingAnchor, constant: -8.0),
                self.datePicker.topAnchor.constraint(equalTo: cell.contentView.topAnchor),
                self.datePicker.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor)
            ])
            return cell
        case (1, _):
            let isTimeSwitch = (self.note.due == nil && indexPath.row == 1) || (self.note.due != nil && indexPath.row == 2)
            if isTimeSwitch {
                return self.switchCell(self.ru ? "Время" : "Time", symbol: "clock.fill", color: .systemBlue, isOn: self.note.due != nil && self.note.hasTime != false, action: #selector(self.timeSwitched(_:)))
            }
            let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
            cell.selectionStyle = .none
            self.timePicker.translatesAutoresizingMaskIntoConstraints = false
            cell.contentView.addSubview(self.timePicker)
            NSLayoutConstraint.activate([
                self.timePicker.centerXAnchor.constraint(equalTo: cell.contentView.centerXAnchor),
                self.timePicker.topAnchor.constraint(equalTo: cell.contentView.topAnchor),
                self.timePicker.bottomAnchor.constraint(equalTo: cell.contentView.bottomAnchor)
            ])
            return cell
        case (2, _):
            return self.switchCell(self.ru ? "Флажок" : "Flag", symbol: "flag.fill", color: .systemOrange, isOn: self.note.flagged == true, action: #selector(self.flagSwitched(_:)))
        case (3, 0):
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            var content = cell.defaultContentConfiguration()
            content.text = self.ru ? "Приоритет" : "Priority"
            let names = self.ru ? ["Нет", "Низкий", "Средний", "Высокий"] : ["None", "Low", "Medium", "High"]
            content.secondaryText = names[max(0, min(3, self.note.priority ?? 0))]
            cell.contentConfiguration = content
            cell.accessoryType = .disclosureIndicator
            return cell
        default:
            let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
            var content = cell.defaultContentConfiguration()
            content.text = self.ru ? "Список" : "List"
            content.secondaryText = self.note.section
            content.image = vgCircleIcon("list.bullet", color: vgReminderListColor(self.note.section), side: 22.0, glyph: 10.0)
            cell.contentConfiguration = content
            cell.accessoryType = .disclosureIndicator
            return cell
        }
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 3 else {
            return
        }
        let sheet = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
        if indexPath.row == 0 {
            let names = self.ru ? ["Нет", "Низкий", "Средний", "Высокий"] : ["None", "Low", "Medium", "High"]
            for (index, name) in names.enumerated() {
                sheet.addAction(UIAlertAction(title: name, style: .default, handler: { [weak self] _ in
                    self?.note.priority = index
                    self?.tableView.reloadData()
                }))
            }
        } else {
            for name in VGNotesStore.sections {
                sheet.addAction(UIAlertAction(title: name, style: .default, handler: { [weak self] _ in
                    self?.note.section = name
                    self?.tableView.reloadData()
                }))
            }
        }
        sheet.addAction(UIAlertAction(title: self.ru ? "Отменить" : "Cancel", style: .cancel))
        sheet.popoverPresentationController?.sourceView = tableView.cellForRow(at: indexPath)
        self.present(sheet, animated: true)
    }

    @objc private func dateSwitched(_ control: UISwitch) {
        if control.isOn {
            let base = Calendar.current.startOfDay(for: Date()).addingTimeInterval(9 * 3600)
            self.datePicker.date = base
            self.timePicker.date = base
            self.note.due = base.timeIntervalSince1970
            self.note.hasTime = false
        } else {
            self.note.due = nil
            self.note.hasTime = nil
        }
        self.tableView.reloadSections(IndexSet(integer: 1), with: .automatic)
    }

    @objc private func timeSwitched(_ control: UISwitch) {
        if control.isOn {
            if self.note.due == nil {
                let base = Date().addingTimeInterval(3600)
                self.datePicker.date = base
                self.note.due = base.timeIntervalSince1970
            }
            let calendar = Calendar.current
            let hour = calendar.component(.hour, from: Date()) + 1
            var components = calendar.dateComponents([.year, .month, .day], from: self.datePicker.date)
            components.hour = min(23, hour)
            components.minute = 0
            if let date = calendar.date(from: components) {
                self.timePicker.date = date
                self.note.due = date.timeIntervalSince1970
            }
            self.note.hasTime = true
        } else {
            self.note.hasTime = false
            self.dateChanged()
        }
        self.tableView.reloadSections(IndexSet(integer: 1), with: .automatic)
    }

    @objc private func flagSwitched(_ control: UISwitch) {
        self.note.flagged = control.isOn
    }
}

// MARK: - Notes: the data

struct VGINote: Codable, Equatable {
    var id: String
    var folder: String
    var text: String
    var created: Double
    var modified: Double
    var pinned: Bool?

    var title: String {
        let first = self.text.split(separator: "\n", omittingEmptySubsequences: true).first.map(String.init) ?? ""
        let trimmed = first.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? (vgRu() ? "Новая заметка" : "New Note") : trimmed
    }

    var preview: String {
        let lines = self.text.split(separator: "\n", omittingEmptySubsequences: true).dropFirst()
        let joined = lines.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return joined.isEmpty ? (vgRu() ? "Нет дополнительного текста" : "No additional text") : joined
    }
}

enum VGINotesStore {
    private static let notesKey = "vadogram.inotes.items"
    private static let foldersKey = "vadogram.inotes.folders"
    static let changed = Notification.Name("vadogram.inotesChanged")

    static var defaultFolder: String {
        return vgRu() ? "Заметки" : "Notes"
    }

    static var folders: [String] {
        get {
            let stored = UserDefaults.standard.stringArray(forKey: foldersKey) ?? []
            return stored.isEmpty ? [defaultFolder] : stored
        }
        set {
            UserDefaults.standard.set(newValue, forKey: foldersKey)
            NotificationCenter.default.post(name: changed, object: nil)
        }
    }

    static var notes: [VGINote] {
        get {
            guard let data = UserDefaults.standard.data(forKey: notesKey), let notes = try? JSONDecoder().decode([VGINote].self, from: data) else {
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

    static func save(_ note: VGINote) {
        var all = notes
        if let index = all.firstIndex(where: { $0.id == note.id }) {
            all[index] = note
        } else {
            all.append(note)
        }
        notes = all
    }

    static func remove(id: String) {
        notes = notes.filter { $0.id != id }
    }
}

private let vgNotesTint = UIColor(red: 0.89, green: 0.66, blue: 0.0, alpha: 1.0)

private func vgNoteDateText(_ time: Double, ru: Bool) -> String {
    let date = Date(timeIntervalSince1970: time)
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
    let calendar = Calendar.current
    if calendar.isDateInToday(date) {
        formatter.timeStyle = .short
        formatter.dateStyle = .none
    } else if calendar.isDateInYesterday(date) {
        return ru ? "Вчера" : "Yesterday"
    } else if let days = calendar.dateComponents([.day], from: date, to: Date()).day, days < 7 {
        formatter.dateFormat = "EEEE"
    } else {
        formatter.dateFormat = "dd.MM.yy"
    }
    return formatter.string(from: date)
}

// MARK: - Notes: folders

final class VGNotesFoldersController: UITableViewController, UISearchResultsUpdating {

    @objc private func vgEditPressed() {
        self.setEditing(!self.isEditing, animated: true)
        VGEditButton.update(self.navigationItem.rightBarButtonItem, editing: self.isEditing)
    }
    private let ru = vgRu()
    private var observer: NSObjectProtocol?
    private var results: VGNotesListController?

    init() {
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let observer = self.observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.vgFixMargins()
        self.title = self.ru ? "Папки" : "Folders"
        self.navigationItem.largeTitleDisplayMode = .never
        let _ = self.vgInstallLargeTitle(self.title ?? "", inHeader: nil)
        self.navigationController?.navigationBar.tintColor = vgNotesTint
        // MARK: VGRAM — a new note at the top too, so it is always one tap away
        self.navigationItem.rightBarButtonItems = [
            VGEditButton.make(for: self, action: #selector(self.vgEditPressed)),
            UIBarButtonItem(image: vgSymbol("square.and.pencil", size: 18.0), style: .plain, target: self, action: #selector(self.composePressed))
        ]
        let results = VGNotesListController(folder: nil)
        results.isSearchResults = true
        results.openEditor = { [weak self] editor in
            self?.navigationController?.pushViewController(editor, animated: true)
        }
        self.results = results
        let search = UISearchController(searchResultsController: results)
        search.searchResultsUpdater = self
        search.searchBar.placeholder = self.ru ? "Поиск" : "Search"
        self.navigationItem.searchController = search
        self.navigationItem.hidesSearchBarWhenScrolling = false
        self.definesPresentationContext = true
        self.observer = NotificationCenter.default.addObserver(forName: VGINotesStore.changed, object: nil, queue: .main, using: { [weak self] _ in
            self?.tableView.reloadData()
        })
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.navigationController?.navigationBar.tintColor = vgNotesTint
        self.navigationController?.toolbar.tintColor = vgNotesTint
        self.navigationController?.setToolbarHidden(false, animated: animated)
        self.toolbarItems = [
            UIBarButtonItem(image: vgSymbol("folder.badge.plus", size: 20.0), style: .plain, target: self, action: #selector(self.newFolderPressed)),
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(image: vgSymbol("square.and.pencil", size: 20.0), style: .plain, target: self, action: #selector(self.composePressed))
        ]
        self.tableView.reloadData()
    }

    func updateSearchResults(for searchController: UISearchController) {
        self.results?.query = searchController.searchBar.text ?? ""
        self.results?.reload()
    }

    @objc private func newFolderPressed() {
        let alert = UIAlertController(title: self.ru ? "Новая папка" : "New Folder", message: self.ru ? "Введите название для этой папки." : "Enter a name for this folder.", preferredStyle: .alert)
        alert.addTextField { field in
            field.placeholder = self.ru ? "Название" : "Name"
            field.autocapitalizationType = .sentences
        }
        alert.addAction(UIAlertAction(title: self.ru ? "Отменить" : "Cancel", style: .cancel))
        alert.addAction(UIAlertAction(title: self.ru ? "Сохранить" : "Save", style: .default, handler: { [weak alert] _ in
            let name = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if name.isEmpty || VGINotesStore.folders.contains(name) {
                return
            }
            VGINotesStore.folders = VGINotesStore.folders + [name]
        }))
        self.present(alert, animated: true)
    }

    @objc private func composePressed() {
        let folder = VGINotesStore.folders.first ?? VGINotesStore.defaultFolder
        let list = VGNotesListController(folder: folder)
        self.navigationController?.pushViewController(list, animated: false)
        list.compose(animated: true)
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return self.ru ? "На iPhone" : "On My iPhone"
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return VGINotesStore.folders.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        let folders = VGINotesStore.folders
        guard indexPath.row < folders.count else {
            return cell
        }
        let name = folders[indexPath.row]
        var content = cell.defaultContentConfiguration()
        content.text = name
        content.image = vgSymbol("folder", size: 20.0)
        content.imageProperties.tintColor = vgNotesTint
        content.secondaryText = "\(VGINotesStore.notes.filter { $0.folder == name }.count)"
        cell.contentConfiguration = content
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let folders = VGINotesStore.folders
        guard indexPath.row < folders.count else {
            return
        }
        self.navigationController?.pushViewController(VGNotesListController(folder: folders[indexPath.row]), animated: true)
    }

    override func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        return true
    }

    override func tableView(_ tableView: UITableView, moveRowAt sourceIndexPath: IndexPath, to destinationIndexPath: IndexPath) {
        var folders = VGINotesStore.folders
        guard sourceIndexPath.row < folders.count else {
            return
        }
        let moved = folders.remove(at: sourceIndexPath.row)
        folders.insert(moved, at: min(destinationIndexPath.row, folders.count))
        VGINotesStore.folders = folders
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let folders = VGINotesStore.folders
        guard indexPath.row < folders.count, folders.count > 1 else {
            return nil
        }
        let name = folders[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: self.ru ? "Удалить" : "Delete", handler: { [weak self] _, _, done in
            guard let self else {
                done(false)
                return
            }
            let alert = UIAlertController(title: self.ru ? "Удалить папку «\(name)»?" : "Delete folder \"\(name)\"?", message: self.ru ? "Все заметки этой папки будут удалены." : "All notes in this folder will be deleted.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: self.ru ? "Отменить" : "Cancel", style: .cancel, handler: { _ in done(false) }))
            alert.addAction(UIAlertAction(title: self.ru ? "Удалить" : "Delete", style: .destructive, handler: { _ in
                VGINotesStore.notes = VGINotesStore.notes.filter { $0.folder != name }
                VGINotesStore.folders = VGINotesStore.folders.filter { $0 != name }
                done(true)
            }))
            self.present(alert, animated: true)
        })
        return UISwipeActionsConfiguration(actions: [delete])
    }
}

// MARK: - Notes: the notes of a folder

private final class VGNoteCell: UITableViewCell {
    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: .subtitle, reuseIdentifier: reuseIdentifier)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func configure(note: VGINote, ru: Bool, showFolder: Bool) {
        var content = UIListContentConfiguration.subtitleCell()
        content.text = note.title
        content.textProperties.font = .systemFont(ofSize: 17.0, weight: .semibold)
        content.textProperties.numberOfLines = 1
        let date = NSMutableAttributedString(string: vgNoteDateText(note.modified, ru: ru) + "  ", attributes: [.font: UIFont.systemFont(ofSize: 15.0), .foregroundColor: UIColor.label])
        date.append(NSAttributedString(string: note.preview, attributes: [.font: UIFont.systemFont(ofSize: 15.0), .foregroundColor: UIColor.secondaryLabel]))
        content.secondaryAttributedText = date
        content.secondaryTextProperties.numberOfLines = 1
        if showFolder {
            content.secondaryAttributedText = {
                let value = NSMutableAttributedString(attributedString: date)
                value.append(NSAttributedString(string: "\n📁 " + note.folder, attributes: [.font: UIFont.systemFont(ofSize: 13.0), .foregroundColor: UIColor.secondaryLabel]))
                return value
            }()
            content.secondaryTextProperties.numberOfLines = 2
        }
        content.textToSecondaryTextVerticalPadding = 3.0
        self.contentConfiguration = content
    }
}

private final class VGNotesListController: UITableViewController {
    private let ru = vgRu()
    let folder: String?
    var query = ""
    var isSearchResults = false
    var openEditor: ((UIViewController) -> Void)?
    private var sections: [(title: String, notes: [VGINote])] = []
    private var observer: NSObjectProtocol?
    private let countLabel = UILabel()

    init(folder: String?) {
        self.folder = folder
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        if let observer = self.observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.vgFixMargins()
        self.title = self.folder ?? (self.ru ? "Поиск" : "Search")
        self.navigationItem.largeTitleDisplayMode = .never
        if !self.isSearchResults {
            let _ = self.vgInstallLargeTitle(self.title ?? "", inHeader: nil)
            // MARK: VGRAM — a new note at the top too, so it is always one tap away
            self.navigationItem.rightBarButtonItem = UIBarButtonItem(image: vgSymbol("square.and.pencil", size: 18.0), style: .plain, target: self, action: #selector(self.composePressed))
        }
        self.tableView.register(VGNoteCell.self, forCellReuseIdentifier: "note")
        self.tableView.rowHeight = UITableView.automaticDimension
        self.tableView.estimatedRowHeight = 64.0
        self.countLabel.font = .systemFont(ofSize: 11.0)
        self.countLabel.textColor = .secondaryLabel
        self.observer = NotificationCenter.default.addObserver(forName: VGINotesStore.changed, object: nil, queue: .main, using: { [weak self] _ in
            self?.reload()
        })
        self.reload()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.reload()
        guard !self.isSearchResults else {
            return
        }
        self.navigationController?.setToolbarHidden(false, animated: animated)
        self.toolbarItems = [
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(customView: self.countLabel),
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(image: vgSymbol("square.and.pencil", size: 20.0), style: .plain, target: self, action: #selector(self.composePressed))
        ]
    }

    func reload() {
        var notes = VGINotesStore.notes
        if let folder = self.folder {
            notes = notes.filter { $0.folder == folder }
        }
        let query = self.query.trimmingCharacters(in: .whitespaces).lowercased()
        if !query.isEmpty {
            notes = notes.filter { $0.text.lowercased().contains(query) }
        } else if self.isSearchResults {
            notes = []
        }
        notes.sort(by: { $0.modified > $1.modified })
        var result: [(String, [VGINote])] = []
        let pinned = notes.filter { $0.pinned == true }
        if !pinned.isEmpty {
            result.append((self.ru ? "Закреплённые" : "Pinned", pinned))
        }
        let calendar = Calendar.current
        let now = Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: self.ru ? "ru_RU" : "en_US")
        for note in notes where note.pinned != true {
            let date = Date(timeIntervalSince1970: note.modified)
            let title: String
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
            if days <= 0 {
                title = self.ru ? "Сегодня" : "Today"
            } else if days == 1 {
                title = self.ru ? "Вчера" : "Yesterday"
            } else if days < 7 {
                title = self.ru ? "Предыдущие 7 дней" : "Previous 7 Days"
            } else if days < 30 {
                title = self.ru ? "Предыдущие 30 дней" : "Previous 30 Days"
            } else if calendar.isDate(date, equalTo: now, toGranularity: .year) {
                formatter.dateFormat = "LLLL"
                title = formatter.string(from: date).capitalized
            } else {
                formatter.dateFormat = "yyyy"
                title = formatter.string(from: date)
            }
            if let index = result.firstIndex(where: { $0.0 == title }) {
                result[index].1.append(note)
            } else {
                result.append((title, [note]))
            }
        }
        self.sections = result.map { (title: $0.0, notes: $0.1) }
        let count = notes.count
        self.countLabel.text = self.ru ? "\(count) \(vgNotesWord(count))" : "\(count) Note" + (count == 1 ? "" : "s")
        self.countLabel.sizeToFit()
        if self.isViewLoaded {
            self.tableView.reloadData()
        }
    }

    @objc private func composePressed() {
        self.compose(animated: true)
    }

    func compose(animated: Bool) {
        let now = Date().timeIntervalSince1970
        let note = VGINote(id: UUID().uuidString, folder: self.folder ?? (VGINotesStore.folders.first ?? VGINotesStore.defaultFolder), text: "", created: now, modified: now, pinned: nil)
        self.navigationController?.pushViewController(VGNoteEditorController(note: note, isNew: true), animated: animated)
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return self.sections.count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        return section < self.sections.count ? self.sections[section].title : nil
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return section < self.sections.count ? self.sections[section].notes.count : 0
    }

    private func note(at indexPath: IndexPath) -> VGINote? {
        guard indexPath.section < self.sections.count, indexPath.row < self.sections[indexPath.section].notes.count else {
            return nil
        }
        return self.sections[indexPath.section].notes[indexPath.row]
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "note", for: indexPath) as! VGNoteCell
        if let note = self.note(at: indexPath) {
            cell.configure(note: note, ru: self.ru, showFolder: self.folder == nil)
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let note = self.note(at: indexPath) else {
            return
        }
        let editor = VGNoteEditorController(note: note, isNew: false)
        if self.isSearchResults, let openEditor = self.openEditor {
            openEditor(editor)
        } else {
            self.navigationController?.pushViewController(editor, animated: true)
        }
    }

    override func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard var note = self.note(at: indexPath) else {
            return nil
        }
        let pin = UIContextualAction(style: .normal, title: nil, handler: { _, _, done in
            note.pinned = !(note.pinned ?? false)
            VGINotesStore.save(note)
            done(true)
        })
        pin.image = vgSymbol(note.pinned == true ? "pin.slash.fill" : "pin.fill")
        pin.backgroundColor = .systemOrange
        return UISwipeActionsConfiguration(actions: [pin])
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let note = self.note(at: indexPath) else {
            return nil
        }
        let delete = UIContextualAction(style: .destructive, title: nil, handler: { _, _, done in
            VGINotesStore.remove(id: note.id)
            done(true)
        })
        delete.image = vgSymbol("trash.fill")
        let move = UIContextualAction(style: .normal, title: nil, handler: { [weak self] _, _, done in
            guard let self else {
                done(false)
                return
            }
            let sheet = UIAlertController(title: self.ru ? "Переместить в папку" : "Move to Folder", message: nil, preferredStyle: .actionSheet)
            for folder in VGINotesStore.folders where folder != note.folder {
                sheet.addAction(UIAlertAction(title: folder, style: .default, handler: { _ in
                    var moved = note
                    moved.folder = folder
                    VGINotesStore.save(moved)
                }))
            }
            sheet.addAction(UIAlertAction(title: self.ru ? "Отменить" : "Cancel", style: .cancel))
            sheet.popoverPresentationController?.sourceView = tableView.cellForRow(at: indexPath)
            self.present(sheet, animated: true)
            done(true)
        })
        move.image = vgSymbol("folder.fill")
        move.backgroundColor = .systemIndigo
        return UISwipeActionsConfiguration(actions: [delete, move])
    }
}

private func vgNotesWord(_ count: Int) -> String {
    let mod10 = count % 10
    let mod100 = count % 100
    if mod10 == 1 && mod100 != 11 {
        return "заметка"
    }
    if (2...4).contains(mod10) && !(12...14).contains(mod100) {
        return "заметки"
    }
    return "заметок"
}

// MARK: - Notes: one note

private final class VGNoteEditorController: UIViewController, UITextViewDelegate {
    private let ru = vgRu()
    private var note: VGINote
    private let isNew: Bool
    private let textView = UITextView()
    private let dateLabel = UILabel()
    private var styling = false

    init(note: VGINote, isNew: Bool) {
        self.note = note
        self.isNew = isNew
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .systemBackground
        self.navigationItem.largeTitleDisplayMode = .never
        self.textView.delegate = self
        self.textView.alwaysBounceVertical = true
        self.textView.keyboardDismissMode = .interactive
        self.textView.textContainerInset = UIEdgeInsets(top: 34.0, left: 14.0, bottom: 40.0, right: 14.0)
        self.textView.backgroundColor = .clear
        self.textView.tintColor = vgNotesTint
        self.textView.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(self.textView)
        NSLayoutConstraint.activate([
            self.textView.leadingAnchor.constraint(equalTo: self.view.leadingAnchor),
            self.textView.trailingAnchor.constraint(equalTo: self.view.trailingAnchor),
            self.textView.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor),
            self.textView.bottomAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.bottomAnchor)
        ])
        self.dateLabel.font = .systemFont(ofSize: 13.0)
        self.dateLabel.textColor = .secondaryLabel
        self.dateLabel.textAlignment = .center
        self.textView.addSubview(self.dateLabel)
        self.updateDateLabel()
        self.textView.attributedText = self.styled(self.note.text)
        let tap = UITapGestureRecognizer(target: self, action: #selector(self.textTapped(_:)))
        tap.cancelsTouchesInView = false
        self.textView.addGestureRecognizer(tap)
        self.updateButtons(editing: self.isNew)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        self.navigationController?.setToolbarHidden(false, animated: animated)
        self.toolbarItems = [
            UIBarButtonItem(image: vgSymbol("checklist", size: 20.0), style: .plain, target: self, action: #selector(self.checklistPressed)),
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(image: vgSymbol("trash", size: 18.0), style: .plain, target: self, action: #selector(self.deletePressed)),
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(image: vgSymbol("square.and.pencil", size: 20.0), style: .plain, target: self, action: #selector(self.newPressed))
        ]
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if self.isNew && self.note.text.isEmpty {
            self.textView.becomeFirstResponder()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.view.endEditing(true)
        self.commit()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        self.dateLabel.frame = CGRect(x: 0.0, y: 8.0, width: self.textView.bounds.width, height: 18.0)
    }

    private func updateDateLabel() {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: self.ru ? "ru_RU" : "en_US")
        formatter.dateStyle = .long
        formatter.timeStyle = .short
        self.dateLabel.text = formatter.string(from: Date(timeIntervalSince1970: self.note.modified))
    }

    private func updateButtons(editing: Bool) {
        var items: [UIBarButtonItem] = []
        if editing {
            items.append(UIBarButtonItem(title: self.ru ? "Готово" : "Done", style: .done, target: self, action: #selector(self.donePressed)))
        }
        let pinned = self.note.pinned == true
        let menu = UIMenu(children: [
            UIAction(title: pinned ? (self.ru ? "Открепить заметку" : "Unpin Note") : (self.ru ? "Закрепить заметку" : "Pin Note"), image: vgSymbol(pinned ? "pin.slash" : "pin"), handler: { [weak self] _ in
                guard let self else {
                    return
                }
                self.note.pinned = !pinned
                self.commit(force: true)
                self.updateButtons(editing: self.textView.isFirstResponder)
            }),
            UIAction(title: self.ru ? "Переместить в папку" : "Move to Folder", image: vgSymbol("folder"), handler: { [weak self] _ in
                self?.moveToFolder()
            }),
            UIAction(title: self.ru ? "Удалить" : "Delete", image: vgSymbol("trash"), attributes: .destructive, handler: { [weak self] _ in
                self?.deletePressed()
            })
        ])
        items.append(UIBarButtonItem(title: nil, image: vgSymbol("ellipsis.circle"), primaryAction: nil, menu: menu))
        items.append(UIBarButtonItem(image: vgSymbol("square.and.arrow.up"), style: .plain, target: self, action: #selector(self.sharePressed(_:))))
        self.navigationItem.rightBarButtonItems = items
    }

    // The first line is the title, like in Notes; a line that starts with ○ or ● is a checklist item
    private func styled(_ text: String) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 17.0), .foregroundColor: UIColor.label])
        let ns = text as NSString
        let firstLine = ns.lineRange(for: NSRange(location: 0, length: 0))
        if firstLine.length > 0 {
            result.addAttribute(.font, value: UIFont.systemFont(ofSize: 28.0, weight: .bold), range: firstLine)
        }
        var location = 0
        while location < ns.length {
            let line = ns.lineRange(for: NSRange(location: location, length: 0))
            if line.length > 0, ns.substring(with: NSRange(location: line.location, length: 1)) == "●" {
                result.addAttribute(.foregroundColor, value: vgNotesTint, range: NSRange(location: line.location, length: 1))
                let rest = NSRange(location: line.location + 1, length: line.length - 1)
                result.addAttribute(.foregroundColor, value: UIColor.secondaryLabel, range: rest)
                result.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: rest)
            } else if line.length > 0, ns.substring(with: NSRange(location: line.location, length: 1)) == "○" {
                result.addAttribute(.foregroundColor, value: UIColor.tertiaryLabel, range: NSRange(location: line.location, length: 1))
            }
            location = line.location + max(1, line.length)
        }
        return result
    }

    private func restyle() {
        guard !self.styling else {
            return
        }
        self.styling = true
        let selection = self.textView.selectedRange
        self.textView.attributedText = self.styled(self.textView.text)
        self.textView.selectedRange = selection
        let ns = self.textView.text as NSString
        let firstLine = ns.lineRange(for: NSRange(location: 0, length: 0))
        let inTitle = selection.location < firstLine.length || (selection.location == firstLine.length && !ns.substring(with: firstLine).hasSuffix("\n"))
        self.textView.typingAttributes = [.font: inTitle ? UIFont.systemFont(ofSize: 28.0, weight: .bold) : UIFont.systemFont(ofSize: 17.0), .foregroundColor: UIColor.label]
        self.styling = false
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        self.updateButtons(editing: true)
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        self.updateButtons(editing: false)
        self.commit()
    }

    func textViewDidChange(_ textView: UITextView) {
        self.restyle()
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        // Return on a checklist line starts the next item; on an empty item it ends the list
        guard text == "\n" else {
            return true
        }
        let ns = textView.text as NSString
        let line = ns.lineRange(for: NSRange(location: range.location, length: 0))
        guard line.length > 0 else {
            return true
        }
        let first = ns.substring(with: NSRange(location: line.location, length: 1))
        guard first == "○" || first == "●" else {
            return true
        }
        let content = ns.substring(with: line).trimmingCharacters(in: .whitespacesAndNewlines)
        if content.count <= 1 {
            textView.textStorage.replaceCharacters(in: NSRange(location: line.location, length: min(2, line.length)), with: "")
            self.restyle()
            return false
        }
        textView.textStorage.replaceCharacters(in: range, with: "\n○ ")
        textView.selectedRange = NSRange(location: range.location + 3, length: 0)
        self.restyle()
        return false
    }

    @objc private func textTapped(_ recognizer: UITapGestureRecognizer) {
        let point = recognizer.location(in: self.textView)
        let adjusted = CGPoint(x: point.x - self.textView.textContainerInset.left, y: point.y - self.textView.textContainerInset.top)
        let index = self.textView.layoutManager.characterIndex(for: adjusted, in: self.textView.textContainer, fractionOfDistanceBetweenInsertionPoints: nil)
        let ns = self.textView.text as NSString
        guard index < ns.length else {
            return
        }
        let line = ns.lineRange(for: NSRange(location: index, length: 0))
        guard line.length > 0, index <= line.location + 1 else {
            return
        }
        let first = ns.substring(with: NSRange(location: line.location, length: 1))
        guard first == "○" || first == "●" else {
            return
        }
        self.textView.textStorage.replaceCharacters(in: NSRange(location: line.location, length: 1), with: first == "○" ? "●" : "○")
        self.restyle()
        self.commit()
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    @objc private func checklistPressed() {
        if !self.textView.isFirstResponder {
            self.textView.becomeFirstResponder()
        }
        let ns = self.textView.text as NSString
        let line = ns.lineRange(for: NSRange(location: self.textView.selectedRange.location, length: 0))
        if line.length > 0, ["○", "●"].contains(ns.substring(with: NSRange(location: line.location, length: 1))) {
            self.textView.textStorage.replaceCharacters(in: NSRange(location: line.location, length: min(2, line.length)), with: "")
        } else {
            self.textView.textStorage.replaceCharacters(in: NSRange(location: line.location, length: 0), with: "○ ")
            self.textView.selectedRange = NSRange(location: self.textView.selectedRange.location + 2, length: 0)
        }
        self.restyle()
    }

    @objc private func donePressed() {
        self.textView.resignFirstResponder()
    }

    private func commit(force: Bool = false) {
        let text = self.textView.text ?? ""
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if !self.isNew || VGINotesStore.notes.contains(where: { $0.id == self.note.id }) {
                VGINotesStore.remove(id: self.note.id)
            }
            return
        }
        if text != self.note.text || force || !VGINotesStore.notes.contains(where: { $0.id == self.note.id }) {
            self.note.text = text
            self.note.modified = Date().timeIntervalSince1970
            VGINotesStore.save(self.note)
            self.updateDateLabel()
        }
    }

    @objc private func sharePressed(_ item: UIBarButtonItem) {
        self.commit()
        vgShare([self.textView.text ?? ""], from: self, item: item)
    }

    @objc private func deletePressed() {
        self.textView.text = ""
        VGINotesStore.remove(id: self.note.id)
        self.navigationController?.popViewController(animated: true)
    }

    @objc private func newPressed() {
        self.commit()
        let now = Date().timeIntervalSince1970
        let note = VGINote(id: UUID().uuidString, folder: self.note.folder, text: "", created: now, modified: now, pinned: nil)
        guard let navigation = self.navigationController else {
            return
        }
        var stack = navigation.viewControllers
        stack.removeLast()
        stack.append(VGNoteEditorController(note: note, isNew: true))
        navigation.setViewControllers(stack, animated: true)
    }

    private func moveToFolder() {
        let sheet = UIAlertController(title: self.ru ? "Переместить в папку" : "Move to Folder", message: nil, preferredStyle: .actionSheet)
        for folder in VGINotesStore.folders where folder != self.note.folder {
            sheet.addAction(UIAlertAction(title: folder, style: .default, handler: { [weak self] _ in
                self?.note.folder = folder
                self?.commit(force: true)
            }))
        }
        sheet.addAction(UIAlertAction(title: self.ru ? "Отменить" : "Cancel", style: .cancel))
        sheet.popoverPresentationController?.barButtonItem = self.navigationItem.rightBarButtonItems?.first
        self.present(sheet, animated: true)
    }
}

// MARK: - Entry points

/// «Напоминания» (what «Заметки» used to be), as a screen or as a tab.
public func vgRemindersController(context: AccountContext, isTab: Bool = false) -> ViewController {
    vgSetLanguage(context: context)
    let controller = VGUIKitHostController(context: context, root: VGRemindersHomeController(), isTab: isTab)
    if isTab {
        let ru = vgRu()
        controller.tabBarItem.title = ru ? "Напоминания" : "Reminders"
        let icon = vgSymbol("checklist", size: 22.0, weight: .semibold)?.withRenderingMode(.alwaysTemplate)
        controller.tabBarItem.image = icon
        controller.tabBarItem.selectedImage = icon
    }
    return controller
}

/// «Заметки» like the iPhone's Notes, as a screen or as a tab.
public func vgINotesController(context: AccountContext, isTab: Bool = false) -> ViewController {
    vgSetLanguage(context: context)
    let controller = VGUIKitHostController(context: context, root: VGNotesFoldersController(), isTab: isTab)
    if isTab {
        let ru = vgRu()
        controller.tabBarItem.title = ru ? "Заметки" : "Notes"
        let icon = vgSymbol("note.text", size: 22.0, weight: .semibold)?.withRenderingMode(.alwaysTemplate)
        controller.tabBarItem.image = icon
        controller.tabBarItem.selectedImage = icon
    }
    return controller
}

/// «В заметки» in the message menu: the message becomes a new note in the first folder.
public func vgAddINoteFromMessage(text: String) {
    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
        return
    }
    let now = Date().timeIntervalSince1970
    VGINotesStore.save(VGINote(id: UUID().uuidString, folder: VGINotesStore.folders.first ?? VGINotesStore.defaultFolder, text: String(trimmed.prefix(20000)), created: now, modified: now, pinned: nil))
}

// MARK: - The order of the bottom tabs (item 293): drag the rows, like moving apps in a list

private final class VGTabOrderController: UITableViewController {
    private let ru = vgRu()
    private var ids: [String]

    init() {
        let all = ["contacts", "music", "calls", "news", "notes", "reminders", "spotify", "chats", "settings"]
        var ordered = VadoGramSettings.tabOrder.filter { all.contains($0) }
        for id in all where !ordered.contains(id) {
            ordered.append(id)
        }
        self.ids = ordered
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func title(_ id: String) -> (String, String) {
        switch id {
        case "contacts":
            return (self.ru ? "Контакты" : "Contacts", "person.crop.circle")
        case "music":
            return (self.ru ? "Музыка" : "Music", "music.note")
        case "calls":
            return (self.ru ? "Звонки" : "Calls", "phone")
        case "news":
            return (self.ru ? "Новости" : "News", "newspaper")
        case "notes":
            return (self.ru ? "Заметки" : "Notes", "note.text")
        case "reminders":
            return (self.ru ? "Напоминания" : "Reminders", "checklist")
        case "spotify":
            return ("Spotify", "beats.headphones")
        case "chats":
            return (self.ru ? "Чаты" : "Chats", "bubble.left.and.bubble.right")
        default:
            return (self.ru ? "Настройки" : "Settings", "gearshape")
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.vgFixMargins()
        self.title = self.ru ? "Порядок вкладок" : "Tab Order"
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: self.ru ? "Готово" : "Done", style: .done, target: self, action: #selector(self.donePressed))
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(title: self.ru ? "Сбросить" : "Reset", style: .plain, target: self, action: #selector(self.resetPressed))
        self.tableView.isEditing = true
    }

    @objc private func donePressed() {
        VadoGramSettings.tabOrder = self.ids
        self.dismiss(animated: true)
    }

    @objc private func resetPressed() {
        VadoGramSettings.tabOrder = []
        self.dismiss(animated: true)
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        return self.ru ? "Перетащи вкладки в нужном порядке. Внизу видны только включённые вкладки." : "Drag the tabs into the order you like. Only the tabs that are on show at the bottom."
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        return self.ids.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        let (title, symbol) = self.title(self.ids[indexPath.row])
        var content = cell.defaultContentConfiguration()
        content.text = title
        content.image = vgSymbol(symbol, size: 18.0)
        cell.contentConfiguration = content
        return cell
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
        let moved = self.ids.remove(at: sourceIndexPath.row)
        self.ids.insert(moved, at: destinationIndexPath.row)
    }
}

func vgPresentTabOrderEditor() {
    guard let host = vgTopHost() else {
        return
    }
    let navigation = UINavigationController(rootViewController: VGTabOrderController())
    if let window = host.view.window {
        navigation.overrideUserInterfaceStyle = window.overrideUserInterfaceStyle
    }
    host.present(navigation, animated: true)
}


// MARK: VGRAM — a big title like iOS's, drawn as the table's first line; the bar shows the small title once it has
// scrolled away. UIKit's own large titles broke here (no safe area from Telegram's screens).
private final class VGLargeTitleHeader: UIView {
    let label = UILabel()
    var observation: NSKeyValueObservation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.addSubview(self.label)
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = max(16.0, self.layoutMargins.left)
        // MARK: VGRAM — the big title sits lower, with air under the bar, like iOS's own Notes and Reminders
        self.label.frame = CGRect(x: side, y: 16.0, width: self.bounds.width - side * 2.0, height: 44.0)
    }
}

private final class VGTitleObservationHolder: UIView {
    var observation: NSKeyValueObservation?
}

private func vgMakeLargeTitleLabel(_ text: String) -> UILabel {
    let label = UILabel()
    label.text = text
    label.font = .systemFont(ofSize: 34.0, weight: .bold)
    label.textColor = .label
    label.adjustsFontSizeToFitWidth = true
    label.minimumScaleFactor = 0.6
    return label
}

extension UITableViewController {
    /// Puts the big title at the top of the table (or into `inHeader`, laid out by its owner) and shows the small title
    /// in the bar once it has scrolled under it. Returns the big title's label.
    func vgInstallLargeTitle(_ text: String, inHeader: UIView?) -> UILabel {
        let small = UILabel()
        small.text = text
        small.font = .systemFont(ofSize: 17.0, weight: .semibold)
        small.textColor = .label
        small.alpha = 0.0
        small.sizeToFit()
        self.navigationItem.titleView = small
        let label: UILabel
        let observer: UIView
        if let inHeader {
            label = vgMakeLargeTitleLabel(text)
            inHeader.addSubview(label)
            let holder = VGTitleObservationHolder()
            holder.isHidden = true
            inHeader.addSubview(holder)
            observer = holder
            holder.observation = self.tableView.observe(\.contentOffset, options: [.new], changeHandler: { [weak small] tableView, _ in
                small?.alpha = tableView.contentOffset.y + tableView.adjustedContentInset.top > 54.0 ? 1.0 : 0.0
            })
        } else {
            let header = VGLargeTitleHeader(frame: CGRect(x: 0.0, y: 0.0, width: self.tableView.bounds.width, height: 68.0))
            header.label.text = text
            header.label.font = .systemFont(ofSize: 34.0, weight: .bold)
            header.label.textColor = .label
            header.label.adjustsFontSizeToFitWidth = true
            header.label.minimumScaleFactor = 0.6
            header.observation = self.tableView.observe(\.contentOffset, options: [.new], changeHandler: { [weak small] tableView, _ in
                small?.alpha = tableView.contentOffset.y + tableView.adjustedContentInset.top > 54.0 ? 1.0 : 0.0
            })
            self.tableView.tableHeaderView = header
            label = header.label
            observer = header
        }
        _ = observer
        return label
    }
}
