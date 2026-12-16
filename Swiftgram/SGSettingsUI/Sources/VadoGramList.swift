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
    case link(id: String, title: String, label: String)
    case iconLink(id: String, icon: String, title: String, label: String)
    case toggle(id: String, title: String, value: Bool)
    case storyPrivacy(title: String, detail: String, enabled: Bool)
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
        guard lhs.index == rhs.index, lhs.sectionIndex == rhs.sectionIndex, lhs.showIcons == rhs.showIcons else {
            return false
        }
        switch (lhs.row, rhs.row) {
        case let (.header(l), .header(r)):
            return l == r
        case let (.link(lId, lTitle, lLabel), .link(rId, rTitle, rLabel)):
            return lId == rId && lTitle == rTitle && lLabel == rLabel
        case let (.iconLink(lId, lIcon, lTitle, lLabel), .iconLink(rId, rIcon, rTitle, rLabel)):
            return lId == rId && lIcon == rIcon && lTitle == rTitle && lLabel == rLabel
        case let (.toggle(lId, lTitle, lValue), .toggle(rId, rTitle, rValue)):
            return lId == rId && lTitle == rTitle && lValue == rValue
        case let (.storyPrivacy(lt, ld, lv), .storyPrivacy(rt, rd, rv)):
            return lt == rt && ld == rd && lv == rv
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
        case let .header(text):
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
            // MARK: VGRAM — the iOS switch
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, type: .regular, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { updated in
                args.toggle(id, updated)
            })
        case let .storyPrivacy(title, detail, enabled):
            let icon = self.showIcons ? vgSettingsIcon(symbol: enabled ? "eye.slash.fill" : "eye.fill", color: 0x6156CB) : nil
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: icon,
                                      title: title, text: detail, value: enabled, type: .regular, maximumNumberOfLines: 0,
                                      sectionId: self.section, style: .blocks, updated: { value in
                args.toggle("storyPrivacy", value)
            })
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case .logo:
            return VadoGramLogoItem(dark: presentationData.theme.overallDarkAppearance, sectionId: self.section)
        case let .richLink(id, icon, title, subtitle):
            let attributedTitle = NSAttributedString(string: title, font: Font.medium(presentationData.fontSize.itemListBaseFontSize), textColor: presentationData.theme.list.itemPrimaryTextColor)
            let shortLabel = subtitle.hasPrefix("@") ? subtitle : ""
            let image = self.showIcons ? vgSettingsIcon(symbol: icon, color: vgHubTint(id)) : nil
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: image, title: title, attributedTitle: attributedTitle, label: shortLabel, sectionId: self.section, style: .blocks, action: {
                args.tap(id)
            })
        }
    }
}

// One colour family per section, independent of the current language.
private func vgHubTint(_ id: String) -> UInt32 {
    switch id {
    case "ghost", "privacy", "security", "hiddenChats":
        return 0x6156CB
    case "themes", "appearance", "profile", "chatList", "tabBar":
        return 0xB64379
    case "messages", "bookmarks", "activity", "ninja":
        return 0x2476CF
    case "calls", "network", "ai", "spotify", "backup":
        return 0x15867D
    case "vipnConnect", "vipnTrial", "vipnChannel":
        return 0x495F9C
    default:
        return 0x586273
    }
}

/// A settings screen built from `sections`, rebuilt whenever a VadoGram setting changes.
/// `tap` gets the id of a link row and the screen itself (to push or present from it).
public func vadoGramListController(context: AccountContext, title: @escaping (String) -> String, sections: @escaping (String) -> [VadoGramListSection], tap: @escaping (String, ViewController?) -> Void, toggle: @escaping (String, Bool) -> Void, search: ((ViewController?) -> Void)? = nil) -> ViewController {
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
    let signal = combineLatest(context.sharedContext.presentationData, changes)
    |> map { presentationData, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let presentationData = vadoGramMonochrome(presentationData) // MARK: VadoGram — black and white
        let locale = presentationData.strings.baseLanguageCode
        var entries: [VadoGramListEntry] = []
        let showIcons = VadoGramSettings.rowIcons
        for (sectionIndex, section) in sections(locale).enumerated() {
            for row in section.rows {
                entries.append(VadoGramListEntry(index: entries.count, sectionIndex: Int32(sectionIndex), row: row, showIcons: showIcons))
            }
        }
        // MARK: VGram — a round search button at the top right when the screen has a search
        var rightNavigationButton: ItemListNavigationButton?
        if let search {
            rightNavigationButton = ItemListNavigationButton(content: .icon(.search), style: .regular, enabled: true, action: {
                search(controllerRef?())
            })
        }
        let state = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title(locale)), leftNavigationButton: nil, rightNavigationButton: rightNavigationButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks), arguments))
    }
    let controller = ItemListController(context: context, state: signal)
    controllerRef = { [weak controller] in
        return controller
    }
    return controller
}

public func vadoGramNotifySettingsChanged() {
    NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
}
