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
    let groupId: String?
    public var rows: [VadoGramListRow]
    public init(id: String? = nil, _ rows: [VadoGramListRow]) {
        self.groupId = id
        self.rows = rows
    }
}

private extension VadoGramListSection {
    func foldID(at position: Int) -> String? {
        guard rows.indices.contains(position), case .header = rows[position] else { return nil }
        if position == 0, let groupId { return "group/" + groupId }
        for row in rows.dropFirst(position + 1) {
            switch row {
            case .header: return nil
            case let .link(id, _, _), let .iconLink(id, _, _, _), let .richLink(id, _, _, _), let .toggle(id, _, _), let .direction(id, _, _, _): return "row/" + id
            case .footer, .logo: continue
            }
        }
        return nil
    }
}

private final class VadoGramListArguments {
    var help: (String) -> Void = { _ in }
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
    let foldId: String?
    let expanded: Bool?
    let helpExpanded: Bool
    let favorite: VGRowFavoriteAction?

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
        guard lhs.foldId == rhs.foldId, lhs.expanded == rhs.expanded, lhs.helpExpanded == rhs.helpExpanded, lhs.favorite?.id == rhs.favorite?.id, lhs.index == rhs.index, lhs.sectionIndex == rhs.sectionIndex, lhs.showIcons == rhs.showIcons else {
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
            if let expanded = self.expanded, let foldId = self.foldId {
                return VGControlItem(data: presentationData, sectionId: self.section, title: text, showIcon: false, open: { args.fold(foldId) }, foldExpanded: expanded)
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
            }, action: {
                args.toggle(id, !value)
            }, vgCompact: true)
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case .logo:
            return VadoGramLogoItem(dark: presentationData.theme.overallDarkAppearance, sectionId: self.section)
        case let .richLink(id, icon, title, subtitle):
            let shortLabel = subtitle.hasPrefix("@") ? subtitle : ""
            let hasHelp = !subtitle.isEmpty && shortLabel.isEmpty
            let image = self.showIcons ? vadoGramIcon(icon, dark: presentationData.theme.overallDarkAppearance) : nil
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: image, title: title, attributedTitle: id == "search" ? NSAttributedString(string: title, font: Font.regular(presentationData.fontSize.itemListBaseFontSize), textColor: presentationData.theme.list.itemSecondaryTextColor) : nil, label: shortLabel, labelStyle: .coloredText(presentationData.theme.list.itemAccentColor), additionalDetailLabel: hasHelp && self.helpExpanded ? subtitle : nil, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
                args.tap(id)
            }, vgMultilineDetail: true, vgDetailAction: hasHelp ? { args.help(id) } : nil, vgCompact: true, vgFavorite: self.favorite)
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
    // v1 stored localized group titles. Keep each account/screen independent; derive
    // v2 keys from stable semantic group IDs or the first actionable row, not its index.
    let suffix = "\(context.account.peerId.toInt64()).\(scope)"
    let foldKey = "vg.folds.list.v2." + suffix
    let legacyKey = "vg.folds.list.v1." + suffix
    let defaults = UserDefaults.standard
    var hidden = Set(defaults.stringArray(forKey: foldKey) ?? [])
    if defaults.object(forKey: foldKey) == nil, let previous = defaults.stringArray(forKey: legacyKey) {
        let lang = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode }
        for locale in Set(["en", "ru", lang]) {
            for section in sections(locale) {
                for (position, row) in section.rows.enumerated() {
                    if case let .header(text) = row, previous.contains(text), let id = section.foldID(at: position) {
                        hidden.insert(id)
                    }
                }
            }
        }
        defaults.set(hidden.sorted(), forKey: foldKey)
        defaults.removeObject(forKey: legacyKey)
    }
    var foldState = VGRAMFoldState(saved: hidden)
    if let favoriteFocus {
        let locale = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode }
        for section in sections(locale) {
            for (position, row) in section.rows.enumerated() {
                guard case .header = row, let id = section.foldID(at: position) else { continue }
                let containsFocus = section.rows.dropFirst(position + 1).prefix {
                    if case .header = $0 { return false }
                    return true
                }.contains { $0.favorite(scope: favoriteScope, section: title(locale), locale: locale)?.id == favoriteFocus }
                if containsFocus { foldState.reveal(id) }
            }
        }
    }
    let folds = ValuePromise<Set<String>>(foldState.hidden, ignoreRepeated: true)
    arguments.fold = { id in
        foldState.toggle(id)
        defaults.set(foldState.saved.sorted(), forKey: foldKey)
        folds.set(foldState.hidden)
    }
    var openHelp: String?
    let helpState = ValuePromise<String?>(nil, ignoreRepeated: true)
    arguments.help = { id in
        openHelp = openHelp == id ? nil : id
        helpState.set(openHelp)
    }
    let signal = combineLatest(context.sharedContext.presentationData, changes, folds.get(), helpState.get())
    |> map { presentationData, _, folded, openHelp -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let presentationData = vadoGramMonochrome(presentationData) // MARK: VadoGram — black and white
        let locale = presentationData.strings.baseLanguageCode
        var entries: [VadoGramListEntry] = []
        let showIcons = VadoGramSettings.rowIcons
        let groups = sections(locale)
        var counts: [String:Int] = [:]
        for group in groups {
            for (position, row) in group.rows.enumerated() {
                if case .header = row, let id = group.foldID(at: position) { counts[id, default: 0] += 1 }
            }
        }
        var index = 0
        for (sectionIndex, section) in groups.enumerated() {
            var visible = true
            for (position,row) in section.rows.enumerated() {
                defer { index += 1 }
                var foldId: String?
                var expanded: Bool?
                if case let .header(text) = row {
                    visible = true
                    if !text.isEmpty, let id = section.foldID(at: position), counts[id] == 1 {
                        foldId = id
                        expanded = !folded.contains(id)
                    }
                }
                if visible {
                    let showHelp: Bool
                    if case let .richLink(id, _, _, _) = row { showHelp = id == openHelp } else { showHelp = false }
                    let favorite = row.favorite(scope: favoriteScope, section: title(locale), locale: locale)?.rowAction(ru: locale.hasPrefix("ru"))
                    entries.append(VadoGramListEntry(index:index, sectionIndex:Int32(sectionIndex), row:row, showIcons:showIcons, foldId:foldId, expanded:expanded, helpExpanded:showHelp, favorite:favorite))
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
