import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import ItemListUI
import CoreLocation
import LocationUI
import SGSimpleSettings
import SGStrings

private enum AyuFakeLocationSection: Int32 {
    case preview
    case main
    case reset
}

private final class AyuFakeLocationArguments {
    let toggle: (Bool) -> Void
    let pick: () -> Void
    let reset: () -> Void

    init(toggle: @escaping (Bool) -> Void, pick: @escaping () -> Void, reset: @escaping () -> Void) {
        self.toggle = toggle
        self.pick = pick
        self.reset = reset
    }
}

private enum AyuFakeLocationEntry: ItemListNodeEntry {
    case preview(point: AyuGramFakeLocation.Point?, enabled: Bool)
    case toggle(title: String, subtitle: String, value: Bool)
    case point(title: String, label: String)
    case footer(text: String)
    case reset(title: String)

    var section: ItemListSectionId {
        switch self {
        case .preview:
            return AyuFakeLocationSection.preview.rawValue
        case .toggle, .point, .footer:
            return AyuFakeLocationSection.main.rawValue
        case .reset:
            return AyuFakeLocationSection.reset.rawValue
        }
    }

    var stableId: Int {
        switch self {
        case .preview:
            return 0
        case .toggle:
            return 1
        case .point:
            return 2
        case .footer:
            return 3
        case .reset:
            return 4
        }
    }

    static func <(lhs: AyuFakeLocationEntry, rhs: AyuFakeLocationEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuFakeLocationArguments
        switch self {
        case let .preview(point, enabled):
            return AyuGramFakeLocationPreviewItem(data: presentationData, point: point, enabled: enabled, sectionId: self.section)
        case let .toggle(title, subtitle, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("location.fill", color: AyuGramRowColor.green), title: title, text: subtitle, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(value)
            })
        case let .point(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("mappin.and.ellipse", color: AyuGramRowColor.red), title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.pick()
            })
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .reset(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.reset()
            })
        }
    }
}

private func ayuFakeLocationEntries(data: PresentationData) -> [AyuFakeLocationEntry] {
    let locale = data.strings.baseLanguageCode
    let s: (String) -> String = { i18n($0, locale) }
    let point = AyuGramFakeLocation.point
    var label = s("Ayu.FakeLocation.PointNone")
    if let point {
        let title = point.title.trimmingCharacters(in: .whitespacesAndNewlines)
        label = title.isEmpty ? AyuGramFakeLocation.coordinateText(point) : title
    }

    var entries: [AyuFakeLocationEntry] = []
    entries.append(.preview(point: point, enabled: AyuGramFakeLocation.isEnabled && point != nil))
    entries.append(.toggle(title: s("Ayu.FakeLocation.Toggle"), subtitle: s("Ayu.FakeLocation.ToggleInfo"), value: AyuGramFakeLocation.isEnabled && point != nil))
    entries.append(.point(title: s("Ayu.FakeLocation.Point"), label: label))
    entries.append(.footer(text: s("Ayu.FakeLocation.Footer")))
    if point != nil {
        entries.append(.reset(title: s("Ayu.FakeLocation.Reset")))
    }
    return entries
}

private func ayuFakeLocationChangesSignal() -> Signal<Int, NoError> {
    return Signal { subscriber in
        var version = 0
        subscriber.putNext(version)
        let observer = NotificationCenter.default.addObserver(forName: AyuGramFakeLocation.didChange, object: nil, queue: .main, using: { _ in
            version += 1
            subscriber.putNext(version)
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

public func ayuGramFakeLocationController(context: AccountContext, favoriteFocus: String? = nil) -> ViewController {
    let favorites = VGFavoriteList(favoriteFocus)
    var pushImpl: ((ViewController) -> Void)?

    let openPicker: (Bool) -> Void = { enableAfter in
        let initial = AyuGramFakeLocation.point.flatMap { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        let controller = LocationPickerController(context: context, style: .glass, updatedPresentationData: nil, mode: .pick, initialLocation: initial, completion: { location, _, _, address, _ in
            AyuGramFakeLocation.point = AyuGramFakeLocation.Point(latitude: location.latitude, longitude: location.longitude, title: address ?? "")
            if enableAfter {
                AyuGramFakeLocation.isEnabled = true
            }
        })
        pushImpl?(controller)
    }

    let arguments = AyuFakeLocationArguments(toggle: { value in
        if value && AyuGramFakeLocation.point == nil {
            openPicker(true)
            NotificationCenter.default.post(name: AyuGramFakeLocation.didChange, object: nil)
            return
        }
        AyuGramFakeLocation.isEnabled = value
    }, pick: {
        openPicker(false)
    }, reset: {
        AyuGramFakeLocation.isEnabled = false
        AyuGramFakeLocation.point = nil
    })

    let signal = combineLatest(context.sharedContext.presentationData, ayuFakeLocationChangesSignal())
    |> deliverOnMainQueue
    |> map { data, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let locale = data.strings.baseLanguageCode
        let entries = ayuFakeLocationEntries(data: data)
        let favoriteLocale = data.strings.baseLanguageCode
        let favoriteSection = i18n("Ayu.FakeLocation.Title", favoriteLocale)
        let scroll = favorites.update(entries.map { entry -> VGFavorite? in
            guard let title = entry.favoriteTitle(favoriteLocale) else { return nil }
            return VGFavorite("detail/location/" + String(entry.stableId), title, favoriteSection)
        })
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text(i18n("Ayu.FakeLocation.Title", locale)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, initialScrollToItem: scroll, animateChanges: true), arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    favorites.install(on: controller, context: context)
    pushImpl = { [weak controller] next in
        (controller?.navigationController as? NavigationController)?.pushViewController(next)
    }
    return controller
}

private extension AyuFakeLocationEntry {
    func favoriteTitle(_ locale: String) -> String? {
        switch self {
        case let .toggle(t, _, _), let .point(t, _), let .reset(t): return t
        default: return nil
        }
    }
}
