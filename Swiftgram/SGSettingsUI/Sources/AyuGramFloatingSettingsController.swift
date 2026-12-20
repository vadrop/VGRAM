import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramPresentationData
import ItemListUI
import SGSimpleSettings
import SGStrings

private enum AyuFloatingSettingsSection: Int32 {
    case preview
    case corner
}

private final class AyuFloatingSettingsArguments {
    let select: (AyuGramFloatingCorner) -> Void

    init(select: @escaping (AyuGramFloatingCorner) -> Void) {
        self.select = select
    }
}

private enum AyuFloatingSettingsEntry: ItemListNodeEntry {
    case preview(corner: AyuGramFloatingCorner)
    case header(text: String)
    case corner(corner: AyuGramFloatingCorner, title: String, selected: Bool)
    case footer(text: String)

    var section: ItemListSectionId {
        switch self {
        case .preview:
            return AyuFloatingSettingsSection.preview.rawValue
        case .header, .corner, .footer:
            return AyuFloatingSettingsSection.corner.rawValue
        }
    }

    var stableId: Int {
        switch self {
        case .preview:
            return 0
        case .header:
            return 1
        case let .corner(corner, _, _):
            return 2 + corner.rawValue
        case .footer:
            return 10
        }
    }

    static func <(lhs: AyuFloatingSettingsEntry, rhs: AyuFloatingSettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuFloatingSettingsArguments
        switch self {
        case let .preview(corner):
            return AyuGramFloatingPreviewItem(data: presentationData, corner: corner, select: { value in
                arguments.select(value)
            }, sectionId: self.section)
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .corner(corner, title, selected):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: selected ? "✓" : "", sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                arguments.select(corner)
            })
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

private func ayuFloatingSettingsEntries(data: PresentationData) -> [AyuFloatingSettingsEntry] {
    let locale = data.strings.baseLanguageCode
    let current = AyuGramFloatingCorner.current
    var entries: [AyuFloatingSettingsEntry] = [.preview(corner: current), .header(text: i18n("Ayu.Floating.CornerHeader", locale))]
    for corner in AyuGramFloatingCorner.allCases {
        entries.append(.corner(corner: corner, title: i18n(corner.titleKey, locale), selected: corner == current))
    }
    entries.append(.footer(text: i18n("Ayu.Floating.Footer", locale)))
    return entries
}

public func ayuGramFloatingSettingsController(context: AccountContext, favoriteFocus: String? = nil) -> ViewController {
    let favorites = VGFavoriteList(favoriteFocus)
    let changes = Signal<Int, NoError> { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: AyuGramFloatingCorner.didChange, object: nil, queue: .main) { _ in
            subscriber.putNext(0)
        }
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    let arguments = AyuFloatingSettingsArguments(select: { corner in
        AyuGramFloatingCorner.current = corner
    })
    let signal = combineLatest(context.sharedContext.presentationData, changes)
    |> deliverOnMainQueue
    |> map { data, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let entries = ayuFloatingSettingsEntries(data: data)
        let favoriteLocale = data.strings.baseLanguageCode
        let favoriteSection = i18n("Ayu.Floating.Title", favoriteLocale)
        let scroll = favorites.update(entries.map { entry -> VGFavorite? in
            guard let title = entry.favoriteTitle(favoriteLocale) else { return nil }
            return VGFavorite("detail/float/" + String(entry.stableId), title, favoriteSection)
        })
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text(i18n("Ayu.Floating.Title", data.strings.baseLanguageCode)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, initialScrollToItem: scroll), arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    favorites.install(on: controller, context: context)
    return controller
}

private extension AyuFloatingSettingsEntry {
    func favoriteTitle(_ locale: String) -> String? {
        switch self {
        case let .corner(_, title, _): return title
        default: return nil
        }
    }
}
