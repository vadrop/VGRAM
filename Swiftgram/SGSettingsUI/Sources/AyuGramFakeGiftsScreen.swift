import Foundation
import UIKit
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import ItemListUI
import OverlayStatusController
import PromptUI
import SGSimpleSettings
import SGStrings
import AyuGramProfileExtras
import GiftStoreScreen

private enum AyuFakeGiftsSection: Int32 {
    case toggle, mine
}

private enum AyuFakeGiftsEntry: ItemListNodeEntry {
    case toggle(id: Int, section: AyuFakeGiftsSection, title: String, value: Bool)
    case destructive(id: Int, section: AyuFakeGiftsSection, title: String)
    case header(id: Int, section: AyuFakeGiftsSection, text: String)
    case footer(id: Int, section: AyuFakeGiftsSection, text: String)
    case status(id: Int, section: AyuFakeGiftsSection, text: String)
    case mine(id: Int, section: AyuFakeGiftsSection, cells: [AyuGramNftGridCell])

    var section: ItemListSectionId {
        switch self {
        case let .toggle(_, section, _, _), let .destructive(_, section, _), let .header(_, section, _), let .footer(_, section, _), let .status(_, section, _), let .mine(_, section, _):
            return section.rawValue
        }
    }

    var stableId: Int {
        switch self {
        case let .toggle(id, _, _, _), let .destructive(id, _, _), let .header(id, _, _), let .footer(id, _, _), let .status(id, _, _), let .mine(id, _, _):
            return id
        }
    }

    static func <(lhs: AyuFakeGiftsEntry, rhs: AyuFakeGiftsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuFakeGiftsArguments
        switch self {
        case let .toggle(_, _, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("gift.fill", color: AyuGramRowColor.purple), title: title, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(value)
            })
        case let .destructive(_, _, title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .destructive, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.removeAll()
            })
        case let .header(_, _, text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .footer(_, _, text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .status(_, _, text):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: text, enabled: false, label: "", sectionId: self.section, style: .blocks, disclosureStyle: .none, action: nil)
        case let .mine(_, _, cells):
            return AyuGramNftGridItem(context: arguments.context, presentationData: presentationData, cells: cells, sectionId: self.section, action: { index in
                arguments.openMine(index)
            })
        }
    }
}

private final class AyuFakeGiftsArguments {
    let context: AccountContext
    let toggle: (Bool) -> Void
    let openMine: (Int) -> Void
    let removeAll: () -> Void

    init(context: AccountContext, toggle: @escaping (Bool) -> Void, openMine: @escaping (Int) -> Void, removeAll: @escaping () -> Void) {
        self.context = context
        self.toggle = toggle
        self.openMine = openMine
        self.removeAll = removeAll
    }
}

private final class AyuFakeGiftsHolder {
    let disposables = DisposableSet()

    deinit {
        self.disposables.dispose()
    }
}

private func ayuFakeSearchKey(_ value: String) -> String {
    return String(String.UnicodeScalarView(value.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
}

private func ayuFakeSlugBase(sample: StarGift.UniqueGift?, title: String) -> String {
    if let sample, let base = sample.slug.split(separator: "-").first, !base.isEmpty {
        return String(base)
    }
    return String(String.UnicodeScalarView(title.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) && $0.isASCII }))
}

private func ayuFakeQuery(_ query: String) -> (name: String, number: Int?) {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    guard let hashIndex = trimmed.lastIndex(of: "#") else {
        return (trimmed, nil)
    }
    let name = String(trimmed[..<hashIndex]).trimmingCharacters(in: .whitespacesAndNewlines)
    let digits = String(trimmed[trimmed.index(after: hashIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
    guard let value = Int(digits), value > 0, value < 10_000_000 else {
        return (name, nil)
    }
    return (name, value)
}

private func ayuFakeFetch(context: AccountContext, slug: String, present: @escaping (ViewController) -> Void, completion: @escaping (StarGift.UniqueGift) -> Void) -> Disposable {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let locale = data.strings.baseLanguageCode
    let progress = OverlayStatusController(theme: data.theme, type: .loading(cancelled: nil))
    present(progress)
    return (AyuGramFakeNftResolver.shared.fetch(engine: context.engine, slug: slug)
    |> deliverOnMainQueue).start(next: { gift in
        progress.dismiss()
        completion(gift)
    }, error: { error in
        progress.dismiss()
        let text: String
        switch error {
        case .alreadyBurned:
            text = i18n("Ayu.ProfileExtras.Error.NftBurned", locale)
        case .invalidSlug:
            text = i18n("Ayu.ProfileExtras.Error.NftNotFound", locale)
        case .generic:
            text = i18n("Ayu.ProfileExtras.Error.Network", locale)
        }
        present(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
    })
}

private func ayuFakeAdd(context: AccountContext, gift: StarGift.UniqueGift, present: (ViewController) -> Void) {
    let data = context.sharedContext.currentPresentationData.with { $0 }
    let locale = data.strings.baseLanguageCode
    let store = AyuGramLocalFakeGifts.shared
    let accountPeerId = context.account.peerId
    if store.contains(slug: gift.slug, accountPeerId: accountPeerId) || store.add(gift, accountPeerId: accountPeerId) {
        HapticFeedback().success()
        present(OverlayStatusController(theme: data.theme, type: .genericSuccess(i18n("Ayu.NftSearch.AddedToast", locale, "\(gift.title) #\(gift.number)"), false)))
    } else {
        present(textAlertController(context: context, title: nil, text: i18n("Ayu.FakeGifts.Limit", locale, "\(AyuGramLocalFakeGifts.limit)"), actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
    }
}

private func ayuFakePicker(context: AccountContext, gift: StarGift.Gift, holder: AyuFakeGiftsHolder) -> GiftStoreFakePicker {
    let locale = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
    let store = AyuGramLocalFakeGifts.shared
    let accountPeerId = context.account.peerId
    return GiftStoreFakePicker(
        addTitle: i18n("Ayu.NftSearch.Add", locale),
        addedTitle: i18n("Ayu.NftSearch.Added", locale),
        numberTitle: i18n("Ayu.FakeGifts.Number", locale),
        subtitle: i18n("Ayu.FakeGifts.CatalogSubtitle", locale),
        isAdded: { uniqueGift in
            return store.contains(slug: uniqueGift.slug, accountPeerId: accountPeerId)
        },
        toggle: { uniqueGift in
            if store.contains(slug: uniqueGift.slug, accountPeerId: accountPeerId) {
                store.remove(slug: uniqueGift.slug, accountPeerId: accountPeerId)
                return true
            }
            return store.add(uniqueGift, accountPeerId: accountPeerId)
        },
        findNumber: { sample, controller in
            guard let parent = controller() else {
                return
            }
            let base = ayuFakeSlugBase(sample: sample, title: gift.title ?? "")
            let prompt = promptController(context: context, text: i18n("Ayu.FakeGifts.NumberTitle", locale, gift.title ?? ""), value: nil, placeholder: i18n("Ayu.NftSearch.NumberPlaceholder", locale), characterLimit: 9, apply: { [weak parent] value in
                guard let value else {
                    return
                }
                let digits = value.trimmingCharacters(in: CharacterSet(charactersIn: "# ").union(.whitespacesAndNewlines))
                guard let number = Int(digits), number > 0, number < 10_000_000 else {
                    return
                }
                let slug = base + "-" + String(number)
                guard AyuGramProfileNft.isValidSlug(slug) else {
                    return
                }
                holder.disposables.add(ayuFakeFetch(context: context, slug: slug, present: { next in
                    parent?.present(next, in: .window(.root))
                }, completion: { uniqueGift in
                    ayuFakeAdd(context: context, gift: uniqueGift, present: { next in
                        parent?.present(next, in: .window(.root))
                    })
                }))
            })
            parent.present(prompt, in: .window(.root))
        },
        updated: store.revisions()
    )
}

public func ayuGramFakeGiftsController(context: AccountContext, favoriteFocus: String? = nil) -> ViewController {
    let favorites = VGFavoriteList(favoriteFocus)
    let holder = AyuFakeGiftsHolder()
    let store = AyuGramLocalFakeGifts.shared
    let accountPeerId = context.account.peerId
    var mine: [StarGift.UniqueGift] = []
    var presentImpl: ((ViewController) -> Void)?

    let arguments = AyuFakeGiftsArguments(context: context, toggle: { value in
        store.isEnabled = value
    }, openMine: { index in
        guard index >= 0, index < mine.count else {
            return
        }
        let gift = mine[index]
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        presentImpl?(textAlertController(context: context, title: nil, text: i18n("Ayu.FakeGifts.RemoveOne", locale, "\(gift.title) #\(gift.number)"), actions: [
            TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: i18n("Ayu.FakeGifts.Remove", locale), action: {
                store.remove(slug: gift.slug, accountPeerId: accountPeerId)
                HapticFeedback().tap()
            })
        ]))
    }, removeAll: {
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        presentImpl?(textAlertController(context: context, title: nil, text: i18n("Ayu.FakeGifts.RemoveAllConfirm", locale), actions: [
            TextAlertAction(type: .genericAction, title: data.strings.Common_Cancel, action: {}),
            TextAlertAction(type: .destructiveAction, title: i18n("Ayu.FakeGifts.RemoveAll", locale), action: {
                store.removeAll(accountPeerId: accountPeerId)
            })
        ]))
    })

    let signal = combineLatest(context.sharedContext.presentationData, store.revisions())
    |> deliverOnMainQueue
    |> map { data, _ -> (ItemListControllerState, (ItemListNodeState, AyuFakeGiftsArguments)) in
        let locale = data.strings.baseLanguageCode
        var entries: [AyuFakeGiftsEntry] = []
        entries.append(.toggle(id: 0, section: .toggle, title: i18n("Ayu.FakeGifts.Toggle", locale), value: store.isEnabled))
        entries.append(.footer(id: 1, section: .toggle, text: i18n("Ayu.FakeGifts.Info", locale)))

        mine = store.gifts(accountPeerId: accountPeerId)
        if mine.isEmpty {
            entries.append(.header(id: 10, section: .mine, text: i18n("Ayu.FakeGifts.Mine", locale, "0")))
            entries.append(.status(id: 11, section: .mine, text: i18n("Ayu.NftSearch.Empty", locale)))
        } else {
            entries.append(.header(id: 10, section: .mine, text: i18n("Ayu.FakeGifts.Mine", locale, "\(mine.count)")))
            let cells = mine.map { gift -> AyuGramNftGridCell in
                return AyuGramNftGridCell(id: "m" + gift.slug, content: .unique(gift, button: i18n("Ayu.FakeGifts.Remove", locale)), isChecked: true)
            }
            entries.append(.mine(id: 12, section: .mine, cells: cells))
            entries.append(.destructive(id: 13, section: .mine, title: i18n("Ayu.FakeGifts.RemoveAll", locale)))
        }

        let favoriteLocale = data.strings.baseLanguageCode
        let favoriteSection = i18n("Ayu.FakeGifts.Title", favoriteLocale)
        let scroll = favorites.update(entries.map { entry -> VGFavorite? in
            guard let title = entry.favoriteTitle(favoriteLocale) else { return nil }
            return VGFavorite("detail/gifts/" + String(entry.stableId), title, favoriteSection)
        })
        let state = ItemListControllerState(presentationData: ItemListPresentationData(data), title: .text(i18n("Ayu.FakeGifts.Title", locale)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: data.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(data), entries: entries, style: .blocks, initialScrollToItem: scroll, animateChanges: true)
        return (state, (listState, arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    favorites.install(on: controller, context: context)
    controller.didDisappear = { _ in
        let _ = holder
    }
    presentImpl = { [weak controller] next in
        controller?.present(next, in: .window(.root))
    }
    return controller
}

private func ayuFakeNumberSlug(query: String, gifts: [StarGift.Gift]) -> String? {
    let parsed = ayuFakeQuery(query)
    guard let number = parsed.number, !parsed.name.isEmpty else {
        return nil
    }
    let key = ayuFakeSearchKey(parsed.name)
    let gift = gifts.first(where: { ayuFakeSearchKey($0.title ?? "") == key }) ?? gifts.first
    guard let gift else {
        return nil
    }
    let slug = ayuFakeSlugBase(sample: nil, title: gift.title ?? "") + "-" + String(number)
    return AyuGramProfileNft.isValidSlug(slug) ? slug : nil
}

private func ayuFakeQuerySlug(query: String, gifts: [StarGift.Gift]) -> String? {
    if let slug = ayuFakeNumberSlug(query: query, gifts: gifts) {
        return slug
    }
    return AyuGramProfileNft.parseSlug(query)
}

public func ayuGramFakeGiftsCatalogController(context: AccountContext) -> ViewController {
    let holder = AyuFakeGiftsHolder()
    let locale = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode
    let configuration = GiftStoreCatalogConfiguration(
        title: i18n("Ayu.FakeGifts.Title", locale),
        placeholder: i18n("Ayu.FakeGifts.SearchPlaceholder", locale),
        emptyText: i18n("Ayu.NftSearch.Empty", locale),
        manageTitle: i18n("Ayu.FakeGifts.Manage", locale),
        subtitle: { count in
            return i18n("Ayu.FakeGifts.CatalogCount", locale, "\(count)")
        },
        queryAction: { query, gifts in
            guard let slug = ayuFakeQuerySlug(query: query, gifts: gifts) else {
                return nil
            }
            return i18n("Ayu.NftSearch.OpenSlug", locale, slug)
        },
        submit: { query, gifts, controller in
            guard let slug = ayuFakeQuerySlug(query: query, gifts: gifts) else {
                return
            }
            holder.disposables.add(ayuFakeFetch(context: context, slug: slug, present: { next in
                controller()?.present(next, in: .window(.root))
            }, completion: { gift in
                ayuFakeAdd(context: context, gift: gift, present: { next in
                    controller()?.present(next, in: .window(.root))
                })
            }))
        },
        makePicker: { gift in
            return ayuFakePicker(context: context, gift: gift, holder: holder)
        },
        manage: { controller in
            controller()?.push(ayuGramFakeGiftsController(context: context))
        }
    )
    return GiftStoreCatalogScreen(context: context, configuration: configuration)
}

private extension AyuFakeGiftsEntry {
    func favoriteTitle(_ locale: String) -> String? {
        switch self {
        case let .toggle(_, _, t, _), let .destructive(_, _, t): return t
        default: return nil
        }
    }
}
