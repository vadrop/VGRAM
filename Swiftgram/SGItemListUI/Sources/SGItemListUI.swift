// MARK: Swiftgram
import SGLogging
import SGSimpleSettings
import SGStrings
import SGAPIToken

import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import MtProtoKit
import MessageUI
import TelegramPresentationData
import TelegramUIPreferences
import ItemListUI
import PresentationDataUtils
import OverlayStatusController
import AccountContext
import AppBundle
import WebKit
import PeerNameColorScreen

// Full help stays in the model for search and inline expansion, not the collapsed row.
public let sgRowDescriptionSeparator = "\u{1F}"

func sgSplitRowText(_ text: String) -> (String, String?) {
    guard let range = text.range(of: sgRowDescriptionSeparator) else {
        return (text, nil)
    }
    let description = String(text[range.upperBound...])
    return (String(text[..<range.lowerBound]), description.isEmpty ? nil : description)
}

public class SGItemListCounter {
    private var _count = 0
    
    public init() {}
    
    public var count: Int {
        _count += 1
        return _count
    }
    
    public func increment(_ amount: Int) {
        _count += amount
    }
    
    public func countWith(_ amount: Int) -> Int {
        _count += amount
        return count
    }
}


public protocol SGItemListSection: Equatable {
    var rawValue: Int32 { get }
}

public final class SGItemListArguments<BoolSetting: Hashable, SliderSetting: Hashable, OneFromManySetting: Hashable, DisclosureLink: Hashable, ActionType: Hashable> {
    let context: AccountContext
    //
    let setBoolValue: (BoolSetting, Bool) -> Void
    let updateSliderValue: (SliderSetting, Int32) -> Void
    let setOneFromManyValue: (OneFromManySetting) -> Void
    let openDisclosureLink: (DisclosureLink) -> Void
    let action: (ActionType) -> Void
    public var toggleSection: ((ItemListSectionId) -> Void)?
    let searchInput: (String) -> Void

    
    public init(
        context: AccountContext,
        //
        setBoolValue: @escaping (BoolSetting, Bool) -> Void = { _,_ in },
        updateSliderValue: @escaping (SliderSetting, Int32) -> Void = { _,_ in },
        setOneFromManyValue: @escaping (OneFromManySetting) -> Void = { _ in },
        openDisclosureLink: @escaping (DisclosureLink) -> Void = { _ in},
        action: @escaping (ActionType) -> Void = { _ in },
        searchInput: @escaping (String) -> Void = { _ in }
    ) {
        self.context = context
        //
        self.setBoolValue = setBoolValue
        self.updateSliderValue = updateSliderValue
        self.setOneFromManyValue = setOneFromManyValue
        self.openDisclosureLink = openDisclosureLink
        self.action = action
        self.searchInput = searchInput
    }
}

public enum SGItemListUIEntry<Section: SGItemListSection, BoolSetting: Hashable, SliderSetting: Hashable, OneFromManySetting: Hashable, DisclosureLink: Hashable, ActionType: Hashable>: ItemListNodeEntry {
    case header(id: Int, section: Section, text: String, badge: String?)
    case toggle(id: Int, section: Section, settingName: BoolSetting, value: Bool, text: String, enabled: Bool)
    case notice(id: Int, section: Section, text: String)
    case percentageSlider(id: Int, section: Section, settingName: SliderSetting, value: Int32)
    case oneFromManySelector(id: Int, section: Section, settingName: OneFromManySetting, text: String, value: String, enabled: Bool)
    case disclosure(id: Int, section: Section, link: DisclosureLink, text: String)
    case peerColorDisclosurePreview(id: Int, section: Section, name: String, color: UIColor)
    case action(id: Int, section: Section, actionType: ActionType, text: String, kind: ItemListActionKind)
    case searchInput(id: Int, section: Section, title: NSAttributedString, text: String, placeholder: String)
    
    public var section: ItemListSectionId {
        switch self {
        case let .header(_, sectionId, _, _):
            return sectionId.rawValue
        case let .toggle(_, sectionId, _, _, _, _):
            return sectionId.rawValue
        case let .notice(_, sectionId, _):
            return sectionId.rawValue
            
        case let .disclosure(_, sectionId, _, _):
            return sectionId.rawValue

        case let .percentageSlider(_, sectionId, _, _):
            return sectionId.rawValue
            
        case let .peerColorDisclosurePreview(_, sectionId, _, _):
            return sectionId.rawValue
        case let .oneFromManySelector(_, sectionId, _, _, _, _):
            return sectionId.rawValue
            
        case let .action(_, sectionId, _, _, _):
            return sectionId.rawValue
            
        case let .searchInput(_, sectionId, _, _, _):
            return sectionId.rawValue
        }
    }
    
    public var stableId: Int {
        switch self {
        case let .header(stableIdValue, _, _, _):
            return stableIdValue
        case let .toggle(stableIdValue, _, _, _, _, _):
            return stableIdValue
        case let .notice(stableIdValue, _, _):
            return stableIdValue
        case let .disclosure(stableIdValue, _, _, _):
            return stableIdValue
        case let .percentageSlider(stableIdValue, _, _, _):
            return stableIdValue
        case let .peerColorDisclosurePreview(stableIdValue, _, _, _):
            return stableIdValue
        case let .oneFromManySelector(stableIdValue, _, _, _, _, _):
            return stableIdValue
        case let .action(stableIdValue, _, _, _, _):
            return stableIdValue
        case let .searchInput(stableIdValue, _, _, _, _):
            return stableIdValue
        }
    }
    
    public static func <(lhs: SGItemListUIEntry, rhs: SGItemListUIEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }
    
    public static func ==(lhs: SGItemListUIEntry, rhs: SGItemListUIEntry) -> Bool {
        switch (lhs, rhs) {
        case let (.header(id1, section1, text1, badge1), .header(id2, section2, text2, badge2)):
            return id1 == id2 && section1 == section2 && text1 == text2 && badge1 == badge2
        
        case let (.toggle(id1, section1, settingName1, value1, text1, enabled1), .toggle(id2, section2, settingName2, value2, text2, enabled2)):
            return id1 == id2 && section1 == section2 && settingName1 == settingName2 && value1 == value2 && text1 == text2 && enabled1 == enabled2
        
        case let (.notice(id1, section1, text1), .notice(id2, section2, text2)):
            return id1 == id2 && section1 == section2 && text1 == text2
        
        case let (.percentageSlider(id1, section1, settingName1, value1), .percentageSlider(id2, section2, settingName2, value2)):
            return id1 == id2 && section1 == section2 && value1 == value2 && settingName1 == settingName2
            
        case let (.disclosure(id1, section1, link1, text1), .disclosure(id2, section2, link2, text2)):
            return id1 == id2 && section1 == section2 && link1 == link2 && text1 == text2

        case let (.peerColorDisclosurePreview(id1, section1, name1, currentColor1), .peerColorDisclosurePreview(id2, section2, name2, currentColor2)):
            return id1 == id2 && section1 == section2 && name1 == name2 && currentColor1 == currentColor2
        
        case let (.oneFromManySelector(id1, section1, settingName1, text1, value1, enabled1), .oneFromManySelector(id2, section2, settingName2, text2, value2, enabled2)):
            return id1 == id2 && section1 == section2 && settingName1 == settingName2 && text1 == text2 && value1 == value2 && enabled1 == enabled2
        case let (.action(id1, section1, actionType1, text1, kind1), .action(id2, section2, actionType2, text2, kind2)):
            return id1 == id2 && section1 == section2 && actionType1 == actionType2 && text1 == text2 && kind1 == kind2
            
        case let (.searchInput(id1, lhsValue1, lhsValue2, lhsValue3, lhsValue4), .searchInput(id2, rhsValue1, rhsValue2, rhsValue3, rhsValue4)):
            return id1 == id2 && lhsValue1 == rhsValue1 && lhsValue2 == rhsValue2 && lhsValue3 == rhsValue3 && lhsValue4 == rhsValue4

        default:
            return false
        }
    }

    
    public func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        return self.item(presentationData: presentationData, arguments: arguments, helpExpanded: false, toggleHelp: nil)
    }

    public func item(presentationData: ItemListPresentationData, arguments: Any, helpExpanded: Bool, toggleHelp: (() -> Void)?, disclosureLabel: String = "", favorite: VGRowFavoriteAction? = nil) -> ListViewItem {
        let arguments = arguments as! SGItemListArguments<BoolSetting, SliderSetting, OneFromManySetting, DisclosureLink, ActionType>
        switch self {
        case let .header(_, _, string, badge):
            if let toggle = arguments.toggleSection, let badge, badge == "vg.open" || badge == "vg.closed" {
                let expanded = badge == "vg.open"
                let section = self.section
                return VGControlItem(data: presentationData, sectionId: section, title: string, showIcon: false, open: { toggle(section) }, foldExpanded: expanded)
            }
            return ItemListSectionHeaderItem(presentationData: presentationData, text: string, badge: badge, sectionId: self.section)
            
        case let .toggle(_, _, setting, value, text, enabled):
            let (title, description) = sgSplitRowText(text)
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: vgRowIcon(for: title, dark: presentationData.theme.overallDarkAppearance), title: title, text: helpExpanded ? description : nil, textColor: .primary, value: value, type: .regular, enabled: enabled, maximumNumberOfLines: 2, sectionId: self.section, style: .blocks, updated: { value in
                arguments.setBoolValue(setting, value)
            }, action: {
                arguments.setBoolValue(setting, !value)
            }, vgHelp: description == nil ? nil : toggleHelp, vgCompact: true, vgFavorite: favorite)
        case let .notice(_, _, string):
            return ItemListTextItem(presentationData: presentationData, text: .markdown(string), sectionId: self.section)
        case let .disclosure(_, _, link, text):
            let (title, description) = sgSplitRowText(text)
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: vgRowIcon(for: title, dark: presentationData.theme.overallDarkAppearance), title: title, titleFont: .regular, label: disclosureLabel, additionalDetailLabel: helpExpanded ? description : nil, sectionId: self.section, style: .blocks, action: {
                arguments.openDisclosureLink(link)
            }, vgMultilineDetail: true, vgDetailAction: description == nil ? nil : toggleHelp, vgCompact: true, vgFavorite: favorite)
        case let .percentageSlider(_, _, setting, value):
            return SliderPercentageItem(
                theme: presentationData.theme,
                strings: presentationData.strings,
                value: value,
                sectionId: self.section,
                systemStyle: .glass,
                updated: { value in
                    arguments.updateSliderValue(setting, value)
                }
            )
        
        case let .peerColorDisclosurePreview(_, _, name, color):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: " ", enabled: false, label: name, labelStyle: .semitransparentBadge(color), centerLabelAlignment: true, sectionId: self.section, style: .blocks, disclosureStyle: .none, action: {
            })
        
        case let .oneFromManySelector(_, _, settingName, text, value, enabled):
            let (title, description) = sgSplitRowText(text)
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: vgRowIcon(for: title, dark: presentationData.theme.overallDarkAppearance), title: title, enabled: enabled, titleFont: .regular, label: value, sgLabelMaximumNumberOfLines: 2, additionalDetailLabel: helpExpanded ? description : nil, sectionId: self.section, style: .blocks, disclosureStyle: .optionArrows, action: {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) // Closing search keyboard if active
                arguments.setOneFromManyValue(settingName)
            }, tag: SGOneFromManyTag(setting: settingName), vgMultilineDetail: true, vgDetailAction: description == nil ? nil : toggleHelp, vgCompact: true, vgFavorite: favorite)
        case let .action(_, _, actionType, text, kind):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: text, kind: kind, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) // Closing search keyboard if active
                    arguments.action(actionType)
            })
        case let .searchInput(_, _, title, text, placeholder):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: title, text: text, placeholder: placeholder, type: .regular(capitalization: false, autocorrection: false), returnKeyType: .done, spacing: 3.0, clearType: .always, selectAllOnFocus: false, secondaryStyle: false, sectionId: self.section, textUpdated: { input in arguments.searchInput(input) }, action: {}, dismissKeyboardOnEnter: true)
        }
    }
}


public func filterSGItemListUIEntrires<Section: SGItemListSection & Hashable, BoolSetting: Hashable, SliderSetting: Hashable, OneFromManySetting: Hashable, DisclosureLink: Hashable, ActionType: Hashable>(
    entries: [SGItemListUIEntry<Section, BoolSetting, SliderSetting, OneFromManySetting, DisclosureLink, ActionType>],
    by searchQuery: String?
) -> [SGItemListUIEntry<Section, BoolSetting, SliderSetting, OneFromManySetting, DisclosureLink, ActionType>] {
    
    guard let query = searchQuery?.lowercased(), !query.isEmpty else {
        return entries
    }
    
    var sectionIdsForEntireIncludion: Set<ItemListSectionId> = []
    var sectionIdsWithMatches: Set<ItemListSectionId> = []
    var filteredEntries: [SGItemListUIEntry<Section, BoolSetting, SliderSetting, OneFromManySetting, DisclosureLink, ActionType>] = []
    
    func entryMatches(_ entry: SGItemListUIEntry<Section, BoolSetting, SliderSetting, OneFromManySetting, DisclosureLink, ActionType>, query: String) -> Bool {
        switch entry {
        case .header(_, _, let text, _):
            return text.lowercased().contains(query)
        case .toggle(_, _, _, _, let text, _):
            return text.lowercased().contains(query)
        case .notice(_, _, let text):
            return text.lowercased().contains(query)
        case .percentageSlider:
            return false // Assuming percentage sliders don't have searchable text
        case .oneFromManySelector(_, _, _, let text, let value, _):
            return text.lowercased().contains(query) || value.lowercased().contains(query)
        case .disclosure(_, _, _, let text):
            return text.lowercased().contains(query)
        case .peerColorDisclosurePreview:
            return false // Never indexed during search
        case .action(_, _, _, let text, _):
            return text.lowercased().contains(query)
        case .searchInput:
            return true // Never hiding search input
        }
    }
    
    // First pass: identify sections with matches
    for entry in entries {
        if entryMatches(entry, query: query) {
            switch entry {
            case .searchInput:
                continue
            default:
                sectionIdsWithMatches.insert(entry.section)
            }
        }
    }
    
    // Second pass: keep matching entries and headers of sections with matches
    for (index, entry) in entries.enumerated() {
        switch entry {
        case .header:
            if entryMatches(entry, query: query) {
                // Will show all entries for the same section
                sectionIdsForEntireIncludion.insert(entry.section)
                if !filteredEntries.contains(entry) {
                    filteredEntries.append(entry)
                }
            }
            // Or show header if something from the section already matched
            if sectionIdsWithMatches.contains(entry.section) {
                if !filteredEntries.contains(entry) {
                    filteredEntries.append(entry)
                }
            }
        default:
            if entryMatches(entry, query: query) {
                if case .notice = entry {
                    // add previous entry to if it's not another notice and if it's not already here
                    // possibly targeting related toggle / setting if we've matched it's description (notice) in search
                    if index > 0 {
                        let previousEntry = entries[index - 1]
                        if case .notice = previousEntry {} else {
                            if !filteredEntries.contains(previousEntry) {
                                filteredEntries.append(previousEntry)
                            }
                        }
                    }
                    if !filteredEntries.contains(entry) {
                        filteredEntries.append(entry)
                    }
                } else {
                    if !filteredEntries.contains(entry) {
                        filteredEntries.append(entry)
                    }
                    // add next entry if it's notice
                    // possibly targeting description (notice) for the currently search-matched toggle/setting
                    if index < entries.count - 1 {
                        let nextEntry = entries[index + 1]
                        if case .notice = nextEntry {
                            if !filteredEntries.contains(nextEntry) {
                                filteredEntries.append(nextEntry)
                            }
                        }
                    }
                }
            } else if sectionIdsForEntireIncludion.contains(entry.section) {
                if !filteredEntries.contains(entry) {
                    filteredEntries.append(entry)
                }
            }
        }
    }
    
    return filteredEntries
}

public final class VGControlItem: ListViewItem, ItemListItem {
    public let sectionId:ItemListSectionId
    public let isAlwaysPlain = true
    public var selectable:Bool { enabled && (open != nil || update != nil || info != nil) }
    public var tag:ItemListItemTag? { rowTag }
    public var approximateHeight:CGFloat { 48 }
    public func selected(listView:ListView) { listView.clearHighlightAnimated(true) }
    let data:ItemListPresentationData
    let title:String
    let subtitle:String
    let symbol:String?
    let enabled:Bool
    let value:Bool?
    let info:(() -> Void)?
    let rowTag:ItemListItemTag?
    let selectedValue:Bool
    let showIcon:Bool
    let destructive:Bool
    let open:(() -> Void)?
    let update:((Bool) -> Void)?
    let titleFont:UIFont
    let detailFont:UIFont
    let journal:Bool
    let fullWidthArchive:Bool
    let foldExpanded:Bool?
    var journalHeader:Bool { journal && symbol == "calendar" && !showIcon && !selectable }
    public init(data:ItemListPresentationData,sectionId:ItemListSectionId,title:String,subtitle:String = "",symbol:String? = nil,enabled:Bool = true,value:Bool? = nil,info:(() -> Void)? = nil,rowTag:ItemListItemTag? = nil,selectedValue:Bool = false,showIcon:Bool? = nil,destructive:Bool = false,journal:Bool = false,fullWidthArchive:Bool = false,open:(() -> Void)? = nil,update:((Bool) -> Void)? = nil,foldExpanded:Bool? = nil) {
        self.foldExpanded = foldExpanded
        self.data = data
        self.sectionId = sectionId
        self.title = title
        self.subtitle = subtitle
        self.symbol = symbol
        self.enabled = enabled
        self.value = value
        self.info = info
        self.rowTag = rowTag
        self.selectedValue = selectedValue
        self.showIcon = symbol == "magnifyingglass" || (showIcon ?? vgRowIconsEnabled())
        self.destructive = destructive
        self.journal = journal
        self.fullWidthArchive = fullWidthArchive
        self.open = open
        self.update = update
        let size = data.fontSize.itemListBaseFontSize
        self.titleFont = foldExpanded != nil ? .systemFont(ofSize: max(12, size - 4), weight: .regular) : journal ? .systemFont(ofSize:max(12,size-5),weight:.semibold) : .systemFont(ofSize:max(15,size-2),weight:.medium)
        self.detailFont = .systemFont(ofSize:journal ? max(15,size-1) : max(12,size-5),weight:.regular)
    }
    public func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = VGControlItemNode()
            let (layout, apply) = node.asyncLayout()(self, params)
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            Queue.mainQueue().async {
                completion(node, {
                    return (nil, { _ in apply() })
                })
            }
        }
    }

    public func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let nodeValue = node() as? VGControlItemNode else {
                return
            }
            let makeLayout = nodeValue.asyncLayout()
            async {
                let (layout, apply) = makeLayout(self, params)
                Queue.mainQueue().async {
                    completion(layout, { _ in
                        apply()
                    })
                }
            }
        }
    }
}

private final class VGControlSurface: UIView {
    private let caption = UILabel()
    private let detail = UILabel()
    private let glyph = UIImageView()
    private let arrow = UIImageView()
    private let infoMark = UIImageView()
    private let archiveSeparator = UIView()
    private let track = UISwitch()
    private let finish = VGQuartz()
    private let iconCrystal = VGQuartz()
    private var model:VGControlItem?
    private var th:CGFloat = 0
    private var dh:CGFloat = 0
    private var showDetails = false
    private var state = false
    private var normalBackgroundColor: UIColor = .clear

    override init(frame:CGRect) {
        super.init(frame:frame)
        // ListViewScroller won't begin a pan over a tracking UIControl.
        // ListView owns both touch cancellation and selection for this entire row.
        isUserInteractionEnabled = false
        layer.cornerCurve = .continuous
        layer.cornerRadius = 15
        clipsToBounds = true
        for part in [caption,detail,glyph,arrow,infoMark,track,archiveSeparator] as [UIView] { addSubview(part) }
        // ListView owns the gesture so a vertical drag over the switch still scrolls.
        track.isUserInteractionEnabled = false
        track.isAccessibilityElement = false
        track.preferredStyle = .sliding
        glyph.contentMode = .center
        glyph.clipsToBounds = true
        glyph.layer.cornerCurve = .continuous
        glyph.layer.cornerRadius = 15
        arrow.contentMode = .center
        infoMark.contentMode = .center
        caption.numberOfLines = 0
        detail.numberOfLines = 1
        infoMark.image = UIImage(systemName:"info.circle",withConfiguration:UIImage.SymbolConfiguration(pointSize:16,weight:.medium))
        isAccessibilityElement = true
    }
    required init?(coder:NSCoder) { fatalError() }

    private func setState(_ on:Bool,animated:Bool) {
        guard let item = model else { return }
        state = on
        let dark = item.data.theme.overallDarkAppearance
        let ru = item.data.strings.baseLanguageCode.hasPrefix("ru")
        accessibilityValue = on ? (ru ? "Вкл." : "On") : (ru ? "Выкл." : "Off")
        track.overrideUserInterfaceStyle = dark ? .dark : .light
        track.onTintColor = dark ? .white : .black
        track.thumbTintColor = dark && on ? .black : .white
        if track.isOn != on {
            track.setOn(on, animated: animated && !UIAccessibility.isReduceMotionEnabled)
        }
    }
    func bind(_ item:VGControlItem,titleHeight:CGFloat,subtitleHeight:CGFloat) {
        // Rebinding a recycled row must clear its old press/fade.
        self.layer.removeAnimation(forKey: "backgroundColor")
        self.showDetails = false
        self.model = item
        self.th = titleHeight
        self.dh = subtitleHeight
        let palette = item.data.theme.list
        let dark = item.data.theme.overallDarkAppearance
        let accent = item.foldExpanded != nil ? VGQuartz.tint(VGQuartz.color, dark: dark) : (item.destructive ? palette.itemDestructiveColor : palette.itemAccentColor)
        backgroundColor = item.fullWidthArchive ? palette.plainBackgroundColor : palette.itemBlocksBackgroundColor.withAlphaComponent(0.94)
        alpha = item.enabled ? 1 : 0.5
        layer.cornerRadius = item.fullWidthArchive ? 0 : (item.journalHeader ? 9 : 15)
        archiveSeparator.backgroundColor = palette.itemPlainSeparatorColor
        archiveSeparator.isHidden = !item.fullWidthArchive || item.foldExpanded != nil || item.journalHeader
        caption.textAlignment = item.journalHeader ? .center : .natural
        caption.font = item.titleFont
        caption.text = item.title
        caption.textColor = item.journalHeader ? palette.itemPrimaryTextColor : item.journal ? palette.itemSecondaryTextColor : (item.destructive ? accent : palette.itemPrimaryTextColor)
        detail.numberOfLines = item.journal ? 0 : 1
        detail.attributedText = nil
        detail.text = item.subtitle
        detail.font = item.detailFont
        detail.textColor = item.journal ? palette.itemPrimaryTextColor : (item.selectedValue ? accent : palette.itemSecondaryTextColor)
        if item.journal && item.symbol == "pencil" {
            let ru = item.data.strings.baseLanguageCode.hasPrefix("ru")
            let divider = (item.subtitle as NSString).range(of: ru ? "\n\nСтало\n" : "\n\nAfter\n")
            if divider.location != NSNotFound {
                let styled = NSMutableAttributedString(string:item.subtitle,attributes:[.font:item.detailFont, .foregroundColor:palette.itemPrimaryTextColor])
                styled.addAttribute(.foregroundColor,value:palette.itemSecondaryTextColor,range:NSRange(location:0,length:divider.location))
                styled.addAttribute(.foregroundColor,value:accent,range:divider)
                detail.attributedText = styled
            }
        }
        glyph.isHidden = !item.showIcon
        glyph.tintColor = accent
        glyph.backgroundColor = item.fullWidthArchive ? .clear : accent.withAlphaComponent(dark ? 0.13 : 0.08)
        let symbol: String
        if item.foldExpanded != nil {
            switch item.title.lowercased() {
            case "цвета", "colors": symbol = "paintpalette.fill"
            case "наборы", "presets": symbol = "square.stack.3d.up.fill"
            case "интерфейс", "interface": symbol = "rectangle.3.group"
            case "чаты и профиль", "chats and profile": symbol = "bubble.left.and.bubble.right.fill"
            case "отправка", "sending": symbol = "paperplane.fill"
            case "воспроизведение", "playback": symbol = "play.circle.fill"
            default: symbol = item.symbol ?? vgRowIconStyle(for: item.title).symbol
            }
        } else {
            symbol = item.symbol ?? vgRowIconStyle(for: item.title).symbol
        }
        let config = UIImage.SymbolConfiguration(pointSize:15,weight:.medium)
        glyph.image = symbol == "vg.ghost" ? vgGhostGlyph(side:19,color:accent,filled:true) : (UIImage(systemName:symbol,withConfiguration:config) ?? UIImage(systemName:"slider.horizontal.3",withConfiguration:config))
        let disclosure = item.foldExpanded.map { $0 ? "chevron.down" : "chevron.right" }
        arrow.image = UIImage(systemName:disclosure ?? (item.selectedValue ? "chevron.up.chevron.down" : "chevron.right"),withConfiguration:UIImage.SymbolConfiguration(pointSize:11,weight:.semibold))
        arrow.tintColor = item.foldExpanded == nil ? palette.itemSecondaryTextColor : accent
        arrow.isHidden = !item.selectable || item.value != nil || (symbol == "magnifyingglass" && item.foldExpanded == nil)
        infoMark.isHidden = item.info == nil
        infoMark.tintColor = palette.itemSecondaryTextColor
        track.isHidden = item.value == nil
        accessibilityLabel = item.journal ? [item.title, item.subtitle].joined(separator:", ") : item.title
        accessibilityHint = item.journal ? nil : item.subtitle
        accessibilityValue = nil
        if let expanded = item.foldExpanded {
            let ru = item.data.strings.baseLanguageCode.hasPrefix("ru")
            accessibilityValue = expanded ? (ru ? "Развёрнуто" : "Expanded") : (ru ? "Свёрнуто" : "Collapsed")
            caption.font = item.titleFont
            caption.text = item.title.uppercased()
            caption.textColor = palette.itemSecondaryTextColor
            arrow.tintColor = palette.itemSecondaryTextColor
            backgroundColor = .clear
            glyph.backgroundColor = .clear
        }
        self.normalBackgroundColor = self.backgroundColor ?? .clear
        accessibilityTraits = !item.enabled ? [.button,.notEnabled] : (item.selectable ? [.button] : [.staticText])
        if let value = item.value { setState(value,animated:false) }
        if let info = item.info {
            let ru = item.data.strings.baseLanguageCode.hasPrefix("ru")
            accessibilityCustomActions = [UIAccessibilityCustomAction(name:ru ? "Описание" : "Details",actionHandler:{ _ in info(); return true })]
        } else { accessibilityCustomActions = nil }
        let material: VGQuartz.Surface = item.foldExpanded != nil ? .control : (item.journalHeader ? .badge : (item.journal ? (item.symbol == "pencil" ? .outgoing : .incoming) : .row))
        finish.attach(layer,size:bounds.size,radius:layer.cornerRadius,dark:dark,weight:item.journalHeader ? 1.2 : 1,surface:material)
        if item.showIcon {
            iconCrystal.attach(glyph.layer,size:CGSize(width:30,height:30),radius:15,dark:dark,weight:1.2)
        }
        setNeedsLayout()
    }
    func highlight(_ active: Bool, point: CGPoint, animated: Bool) {
        guard let model else { return }
        if active && model.selectable {
            showDetails = !infoMark.isHidden && infoMark.frame.contains(point)
            // Use Telegram's current pressed color, not an opacity wash over
            // the entire card and its text. The surface already clips corners.
            self.layer.removeAnimation(forKey: "backgroundColor")
            self.backgroundColor = model.data.theme.list.itemHighlightedBackgroundColor
        } else if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                self.backgroundColor = self.normalBackgroundColor
            }
        } else {
            self.layer.removeAnimation(forKey: "backgroundColor")
            self.backgroundColor = self.normalBackgroundColor
        }
    }
    func activate(details:Bool = true) {
        guard let model, model.enabled else { return }
        if details && showDetails { model.info?(); return }
        if model.value != nil {
            setState(!state,animated:true)
            UISelectionFeedbackGenerator().selectionChanged()
            model.update?(state)
        } else { model.open?() }
    }
    override func accessibilityActivate() -> Bool {
        guard model?.enabled == true else { return false }
        activate(details:false)
        return true
    }
    func light(_ fraction:CGFloat) { finish.move(fraction) }
    override func layoutSubviews() {
        super.layoutSubviews()
        let y = bounds.midY
        if model?.journalHeader == true {
            caption.frame = bounds.insetBy(dx:11,dy:0)
            detail.frame = .zero
            return
        }
        let journal = model?.journal == true
        glyph.frame = CGRect(x:9,y:journal ? 11 : y-15,width:30,height:30)
        if !track.isHidden {
            track.sizeToFit()
            track.center = CGPoint(x: bounds.width - 11 - track.bounds.width / 2, y: y)
        }
        arrow.frame = CGRect(x:bounds.width-27,y:y-12,width:20,height:24)
        let left:CGFloat = glyph.isHidden ? 13 : 49
        let right:CGFloat = track.isHidden ? 32 : 82
        infoMark.frame = CGRect(x:bounds.width-right-44,y:y-22,width:44,height:44)
        let w = max(1,bounds.width-left-right-(infoMark.isHidden ? 0 : 44))
        caption.frame = CGRect(x:left,y:journal ? 11 : floor(y-(th+dh+(dh>0 ? 1 : 0))/2),width:w,height:th)
        detail.frame = CGRect(x:left,y:caption.frame.maxY+(journal ? 5 : 1),width:w,height:dh)
        let stripe = 1.0 / UIScreen.main.scale
        archiveSeparator.frame = CGRect(x: left, y: bounds.height - stripe, width: max(0, bounds.width - left), height: stripe)
    }
}

final class VGControlItemNode: ListViewItemNode, ItemListItemNode {
    var menuAnchor: UIView? { surface }
    private var surface:VGControlSurface?
    private var itemTag:ItemListItemTag?
    var tag:ItemListItemTag? { itemTag }
    init() { super.init(layerBacked:false) }
    override func selected() { surface?.activate() }
    override func setHighlighted(_ highlighted:Bool, at point:CGPoint, animated:Bool) {
        guard let surface else { return }
        super.setHighlighted(highlighted, at: point, animated: animated)
        surface.highlight(highlighted, point: CGPoint(x: point.x - surface.frame.minX, y: point.y - surface.frame.minY), animated: animated)
    }
    override func updateAbsoluteRect(_ rect:CGRect, within containerSize:CGSize) {
        surface?.light(rect.midY/max(1,containerSize.height))
    }
    func asyncLayout() -> (VGControlItem,ListViewItemLayoutParams) -> (ListViewItemNodeLayout,()->Void) {
        return { [weak self] item,params in
            let left = item.fullWidthArchive ? params.leftInset : max(12,params.leftInset)
            let rightInset = item.fullWidthArchive ? params.rightInset : max(12,params.rightInset)
            let width = max(1,params.width-left-rightInset)
            let inset:CGFloat = item.showIcon ? 49 : 13
            let right:CGFloat = item.value == nil ? 32 : 82
            let textWidth = max(1,width-inset-right-(item.info == nil ? 0 : 44))
            let box = CGSize(width:textWidth,height:4096)
            let measuredTitle = item.foldExpanded == nil ? item.title : item.title.uppercased()
            let th = ceil((measuredTitle as NSString).boundingRect(with:box,options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:item.titleFont],context:nil).height)+1
            var dh:CGFloat = item.subtitle.isEmpty || (item.info != nil && !item.selectedValue) ? 0 : ceil(item.detailFont.lineHeight)+1
            if item.journal && !item.subtitle.isEmpty {
                dh = ceil((item.subtitle as NSString).boundingRect(with:CGSize(width:textWidth,height:100000),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:item.detailFont],context:nil).height)+2
            }
            let header = item.journalHeader
            let chipWidth = header && !item.fullWidthArchive ? min(width,ceil((item.title as NSString).size(withAttributes:[.font:item.titleFont]).width)+28) : width
            let height:CGFloat = header ? max(27,th+10) : (item.journal ? max(54,th+dh+27) : max(44,th+dh+(dh>0 ? 12 : 14)))
            let gap:CGFloat = item.fullWidthArchive || item.foldExpanded != nil ? 0 : (header ? 9 : 3)
            let layout = ListViewItemNodeLayout(contentSize:CGSize(width:params.width,height:height+2*gap),insets:.zero)
            return (layout,{
                guard let self else { return }
                let surface = self.surface ?? VGControlSurface(frame:.zero)
                if self.surface == nil {
                    self.surface = surface
                    self.view.addSubview(surface)
                }
                self.itemTag = item.rowTag
                surface.frame = CGRect(x:left+floor((width-chipWidth)/2),y:gap,width:chipWidth,height:height)
                surface.bind(item,titleHeight:th,subtitleHeight:dh)
            })
        }
    }
}
