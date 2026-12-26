// MARK: VadoGram — a small settings list used by the screens of the ported features.
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import ItemListUI
import SGSimpleSettings
import SGItemListUI

public enum VadoGramListRow {
    case header(String)
    case direction(String, Double?, String?, String?)
    case link(id: String, title: String, label: String)
    case iconLink(id: String, icon: String, title: String, label: String)
    case toggle(id: String, title: String, value: Bool)
    case footer(String)
    case logo // MARK: VGram — the wordmark at the top
    case richLink(id: String, icon: String, title: String, subtitle: String)
}

public struct VadoGramListSection {
    public var rows: [VadoGramListRow]
    public init(_ rows: [VadoGramListRow]) {
        self.rows = rows
    }
}

private final class VadoGramListArguments {
    var fold: (String) -> Void = { _ in }
    let tap: (String) -> Void
    let toggle: (String, Bool) -> Void

    init(tap: @escaping (String) -> Void, toggle: @escaping (String, Bool) -> Void) {
        self.tap = tap
        self.toggle = toggle
    }
}

private struct VadoGramListEntry: ItemListNodeEntry {
    let index: Int
    let sectionIndex: Int32
    let row: VadoGramListRow
    let showIcons: Bool
    let expanded: Bool?

    var section: ItemListSectionId {
        return self.sectionIndex
    }

    var stableId: Int {
        return self.index
    }

    static func < (lhs: VadoGramListEntry, rhs: VadoGramListEntry) -> Bool {
        return lhs.index < rhs.index
    }

    static func == (lhs: VadoGramListEntry, rhs: VadoGramListEntry) -> Bool {
        guard lhs.expanded == rhs.expanded, lhs.index == rhs.index, lhs.sectionIndex == rhs.sectionIndex, lhs.showIcons == rhs.showIcons else {
            return false
        }
        switch (lhs.row, rhs.row) {
        case let (.direction(k, v, t, h), .direction(r, w, u, i)):
            return k == r && v == w && t == u && h == i
        case let (.header(l), .header(r)):
            return l == r
        case let (.link(lId, lTitle, lLabel), .link(rId, rTitle, rLabel)):
            return lId == rId && lTitle == rTitle && lLabel == rLabel
        case let (.iconLink(lId, lIcon, lTitle, lLabel), .iconLink(rId, rIcon, rTitle, rLabel)):
            return lId == rId && lIcon == rIcon && lTitle == rTitle && lLabel == rLabel
        case let (.toggle(lId, lTitle, lValue), .toggle(rId, rTitle, rValue)):
            return lId == rId && lTitle == rTitle && lValue == rValue
        case let (.footer(l), .footer(r)):
            return l == r
        case (.logo, .logo):
            return true
        case let (.richLink(lId, lIcon, lTitle, lSubtitle), .richLink(rId, rIcon, rTitle, rSubtitle)):
            return lId == rId && lIcon == rIcon && lTitle == rTitle && lSubtitle == rSubtitle
        default:
            return false
        }
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let args = arguments as! VadoGramListArguments
        switch self.row {
        case let .direction(key, value, title, hint):
            return AyuGramParticleDirectionItem(data: presentationData, direction: value, sectionId: self.section, title: title, hint: hint, allowsAuto: title == nil, updated: { direction in
                UserDefaults.standard.set(direction, forKey: key)
                let name = title == nil ? BananaSnowSettings.didChangeNotification : Notification.Name("VGRAM.listGradient")
                NotificationCenter.default.post(name: name, object: nil)
                vadoGramNotifySettingsChanged()
            })
        case let .header(text):
            if let expanded = self.expanded {
                return VGControlItem(data: presentationData, sectionId: self.section, title: text, showIcon: false, open: { args.fold(text) }, foldExpanded: expanded)
            }
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .link(id, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                args.tap(id)
            })
        case let .iconLink(id, icon, title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: vadoGramIcon(icon, dark: presentationData.theme.overallDarkAppearance), title: title, label: label, sectionId: self.section, style: .blocks, action: {
                args.tap(id)
            })
        case let .toggle(id, title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, type: .regular, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { updated in
                args.toggle(id, updated)
            })
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case .logo:
            return VadoGramLogoItem(dark: presentationData.theme.overallDarkAppearance, sectionId: self.section)
        case let .richLink(id, icon, title, subtitle):
            let shortLabel = subtitle.hasPrefix("@") ? subtitle : ""
            let image = self.showIcons ? vadoGramIcon(icon, dark: presentationData.theme.overallDarkAppearance) : nil
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: image, title: title, attributedTitle: id == "search" ? NSAttributedString(string: title, font: Font.regular(presentationData.fontSize.itemListBaseFontSize), textColor: presentationData.theme.list.itemSecondaryTextColor) : nil, label: shortLabel, labelStyle: .coloredText(presentationData.theme.list.itemAccentColor), additionalDetailLabel: subtitle.isEmpty || !shortLabel.isEmpty ? nil : subtitle, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                args.tap(id)
            }, vgMultilineDetail: true)
        }
    }
}

/// A settings screen built from `sections`, rebuilt whenever a VadoGram setting changes.
/// `tap` gets the id of a link row and the screen itself (to push or present from it).
public func vadoGramListController(context: AccountContext, title: @escaping (String) -> String, favoriteScope: String? = nil, favoriteFocus: String? = nil, sections: @escaping (String) -> [VadoGramListSection], tap: @escaping (String, ViewController?) -> Void, toggle: @escaping (String, Bool) -> Void, search: ((ViewController?) -> Void)? = nil) -> ViewController {
    let favorites = VGFavoriteList(favoriteFocus)
    var controllerRef: (() -> ViewController?)?
    let arguments = VadoGramListArguments(tap: { id in
        tap(id, controllerRef?())
    }, toggle: { id, value in
        toggle(id, value)
    })
    let changes = Signal<Int, NoError> { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: AyuGramSettings.didChange, object: nil, queue: .main, using: { _ in
            subscriber.putNext(0)
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    let scope = favoriteScope ?? title("en")
    let foldKey = "vg.folds.list.v1.\(context.account.peerId.toInt64()).\(scope)"
    var hidden = Set(UserDefaults.standard.stringArray(forKey: foldKey) ?? [])
    let folds = ValuePromise<Set<String>>(hidden, ignoreRepeated:true)
    arguments.fold = { title in
        hidden.formSymmetricDifference([title])
        UserDefaults.standard.set(hidden.sorted(), forKey: foldKey)
        folds.set(hidden)
    }
    let signal = combineLatest(context.sharedContext.presentationData, changes, folds.get())
    |> map { presentationData, _, folded -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let presentationData = vadoGramMonochrome(presentationData) // MARK: VadoGram — black and white
        let locale = presentationData.strings.baseLanguageCode
        var entries: [VadoGramListEntry] = []
        let showIcons = VadoGramSettings.rowIcons
        let groups = sections(locale)
        var counts: [String:Int] = [:]
        for group in groups {
            for case let .header(text) in group.rows { counts[text, default:0] += 1 }
        }
        var index = 0
        for (sectionIndex, section) in groups.enumerated() {
            var visible = true
            for (position,row) in section.rows.enumerated() {
                defer { index += 1 }
                var expanded: Bool?
                if case let .header(text) = row {
                    visible = true
                    if counts[text] == 1 && !text.isEmpty && position + 1 < section.rows.count {
                        let focused = favoriteFocus.map { key in
                            section.rows.dropFirst(position + 1).prefix { candidate in
                                if case .header = candidate { return false }
                                return true
                            }.contains { $0.favorite(scope: favoriteScope, section: title(locale), locale: locale)?.id == key }
                        } ?? false
                        expanded = focused || !folded.contains(text)
                    }
                }
                if visible {
                    entries.append(VadoGramListEntry(index:index, sectionIndex:Int32(sectionIndex), row:row, showIcons:showIcons, expanded:expanded))
                }
                if expanded == false { visible = false }
            }
        }
        // MARK: VGram — a round search button at the top right when the screen has a search
        var rightNavigationButton: ItemListNavigationButton?
        if let search {
            rightNavigationButton = ItemListNavigationButton(content: .icon(.search), style: .regular, enabled: true, action: {
                search(controllerRef?())
            })
        }
        let scroll = favorites.update(entries.map {
            $0.row.favorite(scope: favoriteScope, section: title(locale), locale: locale)
        })
        let state = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title(locale)), leftNavigationButton: nil, rightNavigationButton: rightNavigationButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: scroll), arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    if favoriteScope != nil { favorites.install(on: controller, context: context) }
    controllerRef = { [weak controller] in
        return controller
    }
    return controller
}

public func vadoGramNotifySettingsChanged() {
    NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
}

extension VadoGramListRow {
    func favorite(scope: String?, section: String, locale: String) -> VGFavorite? {
        guard let scope else { return nil }
        let prefix = "list/" + scope + "/"
        switch self {
        case let .link(id, title, _), let .iconLink(id, _, title, _), let .richLink(id, _, title, _), let .toggle(id, title, _):
            guard id != "favorites" else { return nil }
            return VGFavorite(prefix + id, title, section)
        case let .direction(key, _, title, _):
            return VGFavorite(prefix + key, title ?? (locale.hasPrefix("ru") ? "Направление частиц" : "Particle direction"), section)
        case .header, .logo, .footer:
            return nil
        }
    }
}
