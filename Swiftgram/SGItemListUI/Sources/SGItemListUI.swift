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

// MARK: VGRAM — a row's text may carry its description after this separator: "Title\u{1F}Description". The row then
// shows the title in bold with the description under it, in the same card.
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
        let arguments = arguments as! SGItemListArguments<BoolSetting, SliderSetting, OneFromManySetting, DisclosureLink, ActionType>
        func details(_ title:String, _ description:String?) -> (() -> Void)? {
            return description.map { description in
                return {
                    let alert = textAlertController(context: arguments.context, title: title, text: description, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})])
                    arguments.context.sharedContext.mainWindow?.present(alert, on: .root)
                }
            }
        }
        switch self {
        case let .header(_, _, string, badge):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: string, badge: badge, sectionId: self.section)
            
        case let .toggle(_, _, setting, value, text, enabled):
            let (title, description) = sgSplitRowText(text)
            return VGControlItem(data:presentationData,sectionId:self.section,title:title,subtitle:description ?? "",enabled:enabled,value:value,info:details(title,description),update:{ arguments.setBoolValue(setting,$0) })
        case let .notice(_, _, string):
            return ItemListTextItem(presentationData: presentationData, text: .markdown(string), sectionId: self.section)
        case let .disclosure(_, _, link, text):
            let (title, description) = sgSplitRowText(text)
            return VGControlItem(data:presentationData,sectionId:self.section,title:title,subtitle:description ?? "",info:details(title,description),open:{ arguments.openDisclosureLink(link) })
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
            return VGControlItem(data:presentationData,sectionId:self.section,title:title,subtitle:value,enabled:enabled,info:details(title,description),rowTag:SGOneFromManyTag(setting:settingName),selectedValue:true,open:{
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
                arguments.setOneFromManyValue(settingName)
            })
        case let .action(_, _, actionType, text, kind):
            let (title, description) = sgSplitRowText(text)
            return VGControlItem(data:presentationData,sectionId:self.section,title:title,subtitle:description ?? "",destructive:kind == .destructive,open:{
                UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder),to:nil,from:nil,for:nil)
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
    public init(data:ItemListPresentationData,sectionId:ItemListSectionId,title:String,subtitle:String = "",symbol:String? = nil,enabled:Bool = true,value:Bool? = nil,info:(() -> Void)? = nil,rowTag:ItemListItemTag? = nil,selectedValue:Bool = false,showIcon:Bool? = nil,destructive:Bool = false,open:(() -> Void)? = nil,update:((Bool) -> Void)? = nil) {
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
        self.open = open
        self.update = update
        let size = data.fontSize.itemListBaseFontSize
        self.titleFont = .systemFont(ofSize:max(15,size-1),weight:.semibold)
        self.detailFont = .systemFont(ofSize:max(13,size-4),weight:.regular)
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

private final class VGControlSurface: UIControl {
    private let caption = UILabel()
    private let detail = UILabel()
    private let glyph = UIImageView()
    private let arrow = UIImageView()
    private let toggle = UISwitch()
    private let info = UIButton(type:.system)
    private let glow = CAGradientLayer()
    private var tapAction: (() -> Void)?
    private var showInfo: (() -> Void)?
    private var change: ((Bool) -> Void)?
    private var isSearch = false
    private var titleHeight: CGFloat = 0
    private var subtitleHeight: CGFloat = 0

    override init(frame:CGRect) {
        super.init(frame:frame)
        layer.cornerCurve = .continuous
        layer.borderWidth = 0.6
        clipsToBounds = true
        glow.startPoint = CGPoint(x:0,y:0)
        glow.endPoint = CGPoint(x:1,y:1)
        layer.addSublayer(glow)
        let children:[UIView] = [caption,detail,glyph,arrow,toggle,info]
        children.forEach { addSubview($0) }
        glyph.contentMode = .center
        glyph.clipsToBounds = true
        glyph.layer.cornerRadius = 13
        glyph.layer.cornerCurve = .continuous
        caption.numberOfLines = 0
        detail.numberOfLines = 2
        arrow.contentMode = .center
        info.setImage(UIImage(systemName:"info.circle"),for:.normal)
        info.addTarget(self,action:#selector(explain),for:.touchUpInside)
        toggle.addTarget(self,action:#selector(flipped),for:.valueChanged)
        addTarget(self,action:#selector(openRow),for:.touchUpInside)
    }
    required init?(coder:NSCoder) { fatalError() }
    @objc private func explain() { showInfo?() }
    @objc private func flipped() { change?(toggle.isOn) }
    @objc private func openRow() {
        if !toggle.isHidden {
            toggle.setOn(!toggle.isOn,animated:!UIAccessibility.isReduceMotionEnabled)
            flipped()
        } else { tapAction?() }
    }
    override func accessibilityActivate() -> Bool {
        guard isEnabled else { return false }
        openRow()
        return true
    }
    override var isHighlighted:Bool {
        didSet { glow.opacity = isHighlighted ? 1 : 0.22 }
    }
    func bind(_ item:VGControlItem, titleHeight:CGFloat, subtitleHeight:CGFloat) {
        self.titleHeight = titleHeight
        self.subtitleHeight = subtitleHeight
        let theme = item.data.theme
        let palette = theme.list
        let accent = item.destructive ? palette.itemDestructiveColor : palette.itemAccentColor
        let ink = palette.itemPrimaryTextColor
        isSearch = item.symbol == "magnifyingglass"
        layer.cornerRadius = isSearch ? 24 : 19
        layer.borderColor = ink.withAlphaComponent(theme.overallDarkAppearance ? 0.10 : 0.055).cgColor
        backgroundColor = palette.itemBlocksBackgroundColor
        glow.colors = [accent.withAlphaComponent(isSearch ? 0.32 : 0.17).cgColor,accent.withAlphaComponent(0).cgColor]
        glow.opacity = 0.22
        alpha = item.enabled ? 1 : 0.50
        isEnabled = item.enabled
        caption.text = item.title
        caption.textColor = isSearch ? palette.itemSecondaryTextColor : (item.destructive ? accent : ink)
        caption.font = item.titleFont
        detail.text = item.subtitle
        detail.font = item.detailFont
        detail.textColor = item.selectedValue ? accent : palette.itemSecondaryTextColor
        let symbol = item.symbol ?? vgRowIconStyle(for:item.title).symbol
        let config = UIImage.SymbolConfiguration(pointSize:17,weight:.medium)
        glyph.isHidden = !item.showIcon
        glyph.backgroundColor = isSearch ? .clear : accent.withAlphaComponent(theme.overallDarkAppearance ? 0.15 : 0.095)
        glyph.tintColor = accent
        if symbol == "vg.ghost" {
            glyph.image = vgGhostGlyph(side:23,color:accent,filled:true)
        } else {
            glyph.image = UIImage(systemName:symbol,withConfiguration:config) ?? UIImage(systemName:"slider.horizontal.3",withConfiguration:config)
        }
        arrow.image = UIImage(systemName:item.selectedValue ? "chevron.up.chevron.down" : "chevron.right",withConfiguration:UIImage.SymbolConfiguration(pointSize:12,weight:.semibold))
        arrow.tintColor = palette.itemSecondaryTextColor.withAlphaComponent(0.6)
        arrow.isHidden = item.value != nil || isSearch
        toggle.onTintColor = accent
        toggle.isHidden = item.value == nil
        toggle.isEnabled = item.enabled
        toggle.setOn(item.value ?? false,animated:false)
        toggle.accessibilityLabel = item.title
        toggle.accessibilityHint = item.subtitle
        info.isHidden = item.info == nil
        info.isEnabled = item.enabled
        info.tintColor = palette.itemSecondaryTextColor
        info.accessibilityLabel = item.data.strings.baseLanguageCode.hasPrefix("ru") ? "Описание" : "Details"
        tapAction = item.open
        showInfo = item.info
        change = item.update
        caption.isAccessibilityElement = false
        detail.isAccessibilityElement = false
        isAccessibilityElement = item.value == nil && item.info == nil
        if item.value == nil && item.info != nil {
            caption.isAccessibilityElement = true
            caption.accessibilityTraits = .button
            caption.isUserInteractionEnabled = false
            caption.accessibilityCustomActions = [UIAccessibilityCustomAction(name:item.title,actionHandler:{ [weak self] _ in
                self?.accessibilityActivate() ?? false
            })]
        }
        accessibilityLabel = [item.title,item.subtitle].filter { !$0.isEmpty }.joined(separator:", ")
        accessibilityTraits = .button
        setNeedsLayout()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        glow.frame = bounds
        CATransaction.commit()
        let y = bounds.midY
        glyph.frame = CGRect(x:isSearch ? 6 : 12,y:y-19,width:38,height:38)
        let left:CGFloat = glyph.isHidden ? 16 : (isSearch ? 45 : 62)
        toggle.sizeToFit()
        toggle.center = CGPoint(x:bounds.width-14-toggle.bounds.width/2,y:y)
        arrow.frame = CGRect(x:bounds.width-35,y:y-16,width:25,height:32)
        let right:CGFloat = toggle.isHidden ? (isSearch ? 14 : 40) : 76
        info.frame = CGRect(x:bounds.width-right-42,y:y-22,width:44,height:44)
        let textWidth = max(1,bounds.width-left-right-(info.isHidden ? 0 : 42))
        let gap:CGFloat = subtitleHeight > 0 ? 3 : 0
        caption.frame = CGRect(x:left,y:floor(y-(titleHeight+subtitleHeight+gap)/2),width:textWidth,height:titleHeight)
        detail.frame = CGRect(x:left,y:caption.frame.maxY+gap,width:textWidth,height:subtitleHeight)
    }
}

private final class VGControlItemNode: ListViewItemNode, ItemListItemNode {
    private var surface: VGControlSurface?
    private var itemTag: ItemListItemTag?
    var tag: ItemListItemTag? { itemTag }
    init() { super.init(layerBacked:false) }
    func asyncLayout() -> (VGControlItem,ListViewItemLayoutParams) -> (ListViewItemNodeLayout,()->Void) {
        return { [weak self] item,params in
            let left = max(15,params.leftInset)
            let width = max(1,params.width-left-max(15,params.rightInset))
            let search = item.symbol == "magnifyingglass"
            let inset:CGFloat = item.showIcon ? (search ? 45 : 62) : 16
            let right:CGFloat = item.value == nil ? (search ? 14 : 40) : 76
            let textWidth = max(1,width-inset-right-(item.info == nil ? 0 : 42))
            let box = CGSize(width:textWidth,height:4096)
            let th = ceil((item.title as NSString).boundingRect(with:box,options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:item.titleFont],context:nil).height)+1
            let dh:CGFloat = item.subtitle.isEmpty ? 0 : ceil(min(item.detailFont.lineHeight*2,(item.subtitle as NSString).boundingRect(with:box,options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:[.font:item.detailFont],context:nil).height))+1
            let height:CGFloat = max(search ? 49 : 62,th+dh+(dh>0 ? 26 : 22))
            let layout = ListViewItemNodeLayout(contentSize:CGSize(width:params.width,height:height+8),insets:.zero)
            return (layout,{
                guard let self else { return }
                let control = self.surface ?? VGControlSurface(frame:.zero)
                if self.surface == nil {
                    self.surface = control
                    self.view.addSubview(control)
                }
                self.itemTag = item.rowTag
                control.frame = CGRect(x:left,y:4,width:width,height:height)
                control.bind(item,titleHeight:th,subtitleHeight:dh)
            })
        }
    }
}
