import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import ItemListUI
import PromptUI
import SGSimpleSettings
import SGStrings

private enum AyuNotifyRulesSection: Int32 {
    case quiet
    case keywords
    case alerts
}

private enum AyuNotifyRulesField {
    case quietStart
    case quietEnd
    case keywords
}

private final class AyuNotifyRulesArguments {
    let update: ((inout AyuGramNotificationRules) -> Void) -> Void
    let edit: (AyuNotifyRulesField) -> Void

    init(update: @escaping ((inout AyuGramNotificationRules) -> Void) -> Void, edit: @escaping (AyuNotifyRulesField) -> Void) {
        self.update = update
        self.edit = edit
    }
}

private enum AyuNotifyRulesEntry: ItemListNodeEntry {
    case quietHeader(String)
    case quietToggle(String, Bool)
    case quietStart(String, String)
    case quietEnd(String, String)
    case quietFooter(String)
    case keywordsHeader(String)
    case keywordsToggle(String, Bool)
    case keywordsList(String, String)
    case keywordsHide(String, Bool)
    case keywordsQuiet(String, Bool)
    case keywordsMentions(String, Bool)
    case keywordsFooter(String)
    case alertsHeader(String)
    case alertsDeleted(String, Bool)
    case alertsEdited(String, Bool)
    case alertsChats(String, Bool)
    case alertsGroups(String, Bool)
    case alertsFooter(String)

    var section: ItemListSectionId {
        switch self {
        case .quietHeader, .quietToggle, .quietStart, .quietEnd, .quietFooter:
            return AyuNotifyRulesSection.quiet.rawValue
        case .keywordsHeader, .keywordsToggle, .keywordsList, .keywordsHide, .keywordsQuiet, .keywordsMentions, .keywordsFooter:
            return AyuNotifyRulesSection.keywords.rawValue
        case .alertsHeader, .alertsDeleted, .alertsEdited, .alertsChats, .alertsGroups, .alertsFooter:
            return AyuNotifyRulesSection.alerts.rawValue
        }
    }

    var stableId: Int {
        switch self {
        case .quietHeader: return 0
        case .quietToggle: return 1
        case .quietStart: return 2
        case .quietEnd: return 3
        case .quietFooter: return 4
        case .keywordsHeader: return 10
        case .keywordsToggle: return 11
        case .keywordsList: return 12
        case .keywordsHide: return 13
        case .keywordsQuiet: return 14
        case .keywordsMentions: return 15
        case .keywordsFooter: return 16
        case .alertsHeader: return 20
        case .alertsDeleted: return 21
        case .alertsEdited: return 22
        case .alertsChats: return 23
        case .alertsGroups: return 24
        case .alertsFooter: return 25
        }
    }

    static func <(lhs: AyuNotifyRulesEntry, rhs: AyuNotifyRulesEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuNotifyRulesArguments
        func toggle(_ symbol: String, _ color: UIColor, _ title: String, _ value: Bool, _ apply: @escaping (inout AyuGramNotificationRules, Bool) -> Void) -> ListViewItem {
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon(symbol, color: color), title: title, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.update { rules in
                    apply(&rules, value)
                }
            })
        }
        func row(_ title: String, _ label: String, _ action: @escaping () -> Void) -> ListViewItem {
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: action)
        }
        func check(_ title: String, _ selected: Bool, _ action: @escaping () -> Void) -> ListViewItem {
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: selected ? "✓" : "", sectionId: self.section, style: .blocks, disclosureStyle: .none, action: action)
        }
        switch self {
        case let .quietHeader(text), let .keywordsHeader(text), let .alertsHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .quietFooter(text), let .keywordsFooter(text), let .alertsFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .quietToggle(title, value):
            return toggle("moon.fill", AyuGramRowColor.indigo, title, value) { $0.quietHours = $1 }
        case let .quietStart(title, label):
            return row(title, label) { arguments.edit(.quietStart) }
        case let .quietEnd(title, label):
            return row(title, label) { arguments.edit(.quietEnd) }
        case let .keywordsToggle(title, value):
            return toggle("text.magnifyingglass", AyuGramRowColor.teal, title, value) { $0.keywordFilter = $1 }
        case let .keywordsList(title, label):
            return row(title, label) { arguments.edit(.keywords) }
        case let .keywordsHide(title, selected):
            return check(title, selected) { arguments.update { $0.keywordHide = true } }
        case let .keywordsQuiet(title, selected):
            return check(title, selected) { arguments.update { $0.keywordHide = false } }
        case let .keywordsMentions(title, value):
            return toggle("at", AyuGramRowColor.blue, title, value) { $0.keywordMentions = $1 }
        case let .alertsDeleted(title, value):
            return toggle("trash.fill", AyuGramRowColor.red, title, value) { $0.deletedAlerts = $1 }
        case let .alertsEdited(title, value):
            return toggle("pencil", AyuGramRowColor.orange, title, value) { $0.editedAlerts = $1 }
        case let .alertsChats(title, value):
            return toggle("bubble.left.and.exclamationmark.bubble.right.fill", AyuGramRowColor.pink, title, value) { $0.chatDeletedAlerts = $1 }
        case let .alertsGroups(title, value):
            return toggle("person.3.fill", AyuGramRowColor.purple, title, value) { $0.alertsInGroups = $1 }
        }
    }
}

private func ayuNotifyRulesEntries(data: PresentationData, rules: AyuGramNotificationRules) -> [AyuNotifyRulesEntry] {
    let locale = data.strings.baseLanguageCode
    var entries: [AyuNotifyRulesEntry] = []
    entries.append(.quietHeader(i18n("Ayu.NotifyRules.Quiet.Header", locale)))
    entries.append(.quietToggle(i18n("Ayu.NotifyRules.Quiet.Toggle", locale), rules.quietHours))
    if rules.quietHours {
        entries.append(.quietStart(i18n("Ayu.NotifyRules.Quiet.From", locale), AyuGramNotificationRules.formatTime(rules.quietStart)))
        entries.append(.quietEnd(i18n("Ayu.NotifyRules.Quiet.To", locale), AyuGramNotificationRules.formatTime(rules.quietEnd)))
    }
    entries.append(.quietFooter(i18n("Ayu.NotifyRules.Quiet.Footer", locale)))

    entries.append(.keywordsHeader(i18n("Ayu.NotifyRules.Keywords.Header", locale)))
    entries.append(.keywordsToggle(i18n("Ayu.NotifyRules.Keywords.Toggle", locale), rules.keywordFilter))
    if rules.keywordFilter {
        let count = rules.keywords.isEmpty ? i18n("Ayu.NotifyRules.Keywords.None", locale) : "\(rules.keywords.count)"
        entries.append(.keywordsList(i18n("Ayu.NotifyRules.Keywords.List", locale), count))
        entries.append(.keywordsHide(i18n("Ayu.NotifyRules.Keywords.Hide", locale), rules.keywordHide))
        entries.append(.keywordsQuiet(i18n("Ayu.NotifyRules.Keywords.Quiet", locale), !rules.keywordHide))
        entries.append(.keywordsMentions(i18n("Ayu.NotifyRules.Keywords.Mentions", locale), rules.keywordMentions))
    }
    entries.append(.keywordsFooter(i18n("Ayu.NotifyRules.Keywords.Footer", locale)))

    entries.append(.alertsHeader(i18n("Ayu.NotifyRules.Alerts.Header", locale)))
    entries.append(.alertsDeleted(i18n("Ayu.NotifyRules.Alerts.Deleted", locale), rules.deletedAlerts))
    entries.append(.alertsEdited(i18n("Ayu.NotifyRules.Alerts.Edited", locale), rules.editedAlerts))
    entries.append(.alertsChats(i18n("Ayu.NotifyRules.Alerts.Chats", locale), rules.chatDeletedAlerts))
    if rules.alertsEnabled {
        entries.append(.alertsGroups(i18n("Ayu.NotifyRules.Alerts.Groups", locale), rules.alertsInGroups))
    }
    entries.append(.alertsFooter(i18n("Ayu.NotifyRules.Alerts.Footer", locale)))
    return entries
}

public func ayuGramNotificationRulesController(context: AccountContext, favoriteFocus: String? = nil) -> ViewController {
    let favorites = VGFavoriteList(favoriteFocus)
    let changes = Signal<Int, NoError> { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: AyuGramNotificationRules.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    var presentImpl: ((ViewController) -> Void)?
    let update: ((inout AyuGramNotificationRules) -> Void) -> Void = { transform in
        let language = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
        AyuGramNotificationRules.update { rules in
            transform(&rules)
            rules.language = language
        }
    }
    let arguments = AyuNotifyRulesArguments(update: update, edit: { field in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let locale = presentationData.strings.baseLanguageCode
        let rules = AyuGramNotificationRules.current
        switch field {
        case .quietStart, .quietEnd:
            let isStart = field == .quietStart
            let value = AyuGramNotificationRules.formatTime(isStart ? rules.quietStart : rules.quietEnd)
            presentImpl?(promptController(context: context, text: i18n(isStart ? "Ayu.NotifyRules.Quiet.From" : "Ayu.NotifyRules.Quiet.To", locale), subtitle: i18n("Ayu.NotifyRules.Quiet.Prompt", locale), value: value, placeholder: "23:00", characterLimit: 5, apply: { value in
                guard let value, let minute = AyuGramNotificationRules.parseTime(value) else {
                    return
                }
                update { rules in
                    if isStart {
                        rules.quietStart = minute
                    } else {
                        rules.quietEnd = minute
                    }
                }
            }))
        case .keywords:
            presentImpl?(promptController(context: context, text: i18n("Ayu.NotifyRules.Keywords.List", locale), subtitle: i18n("Ayu.NotifyRules.Keywords.Prompt", locale), value: rules.keywords.joined(separator: ", "), placeholder: i18n("Ayu.NotifyRules.Keywords.Placeholder", locale), characterLimit: 4000, apply: { value in
                guard let value else {
                    return
                }
                let keywords = AyuGramNotificationRules.parseKeywords(value)
                update { rules in
                    rules.keywords = keywords
                }
            }))
        }
    })
    let signal = combineLatest(context.sharedContext.presentationData, changes)
    |> deliverOnMainQueue
    |> map { data, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let entries = ayuNotifyRulesEntries(data: data, rules: AyuGramNotificationRules.current)
        let favoriteLocale = data.strings.baseLanguageCode
        let favoriteSection = i18n("Ayu.NotifyRules.Title", favoriteLocale)
        let scroll = favorites.update(entries.map { entry -> VGFavorite? in
            guard let title = entry.favoriteTitle(favoriteLocale) else { return nil }
            return VGFavorite("detail/rules/" + String(entry.stableId), title, favoriteSection)
        })
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text(i18n("Ayu.NotifyRules.Title", data.strings.baseLanguageCode)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, initialScrollToItem: scroll), arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    favorites.install(on: controller, context: context)
    presentImpl = { [weak controller] next in
        controller?.present(next, in: .window(.root))
    }
    return controller
}

private extension AyuNotifyRulesEntry {
    func favoriteTitle(_ locale: String) -> String? {
        switch self {
        case let .quietToggle(t, _), let .quietStart(t, _), let .quietEnd(t, _), let .keywordsToggle(t, _),
             let .keywordsList(t, _), let .keywordsHide(t, _), let .keywordsQuiet(t, _), let .keywordsMentions(t, _),
             let .alertsDeleted(t, _), let .alertsEdited(t, _), let .alertsChats(t, _), let .alertsGroups(t, _): return t
        default: return nil
        }
    }
}
