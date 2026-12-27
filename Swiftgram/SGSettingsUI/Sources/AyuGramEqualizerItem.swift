import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI
import SGSimpleSettings
import SGStrings

final class AyuGramEqualizerItem: ListViewItem, ItemListItem {
    let data: ItemListPresentationData
    let values: [Int32]
    let sectionId: ItemListSectionId
    let updated: (Int, Int32) -> Void
    let reset: () -> Void

    init(data: ItemListPresentationData, values: [Int32], sectionId: ItemListSectionId, updated: @escaping (Int, Int32) -> Void, reset: @escaping () -> Void) {
        self.data = data
        self.values = values
        self.sectionId = sectionId
        self.updated = updated
        self.reset = reset
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        Queue.mainQueue().async {
            let node = AyuGramEqualizerItemNode()
            let layout = node.update(self, params: params, neighbors: neighbors)
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            completion(node, { (nil, { _ in }) })
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let node = node() as? AyuGramEqualizerItemNode else {
                return
            }
            completion(node.update(self, params: params, neighbors: neighbors), { _ in })
        }
    }
}

private final class AyuGramEqualizerItemNode: ListViewItemNode {
    private let backgroundNode = ASDisplayNode()
    private let topStripeNode = ASDisplayNode()
    private let bottomStripeNode = ASDisplayNode()
    private let maskNode = ASImageNode()
    private let titleLabel = UILabel()
    private let resetButton = VGSettingsPressButton(frame: .zero)
    private let equalizer = AyuGramEqualizerView(frame: .zero)
    private var item: AyuGramEqualizerItem?

    init() {
        super.init(layerBacked: false)
        self.backgroundNode.isLayerBacked = true
        self.topStripeNode.isLayerBacked = true
        self.bottomStripeNode.isLayerBacked = true
        self.addSubnode(self.backgroundNode)
        self.addSubnode(self.topStripeNode)
        self.addSubnode(self.bottomStripeNode)
        self.addSubnode(self.maskNode)
        self.view.addSubview(self.titleLabel)
        self.view.addSubview(self.resetButton)
        self.view.addSubview(self.equalizer)
        self.titleLabel.isAccessibilityElement = false
        self.resetButton.addTarget(self, action: #selector(self.resetPressed), for: .touchUpInside)
    }

    @objc private func resetPressed() {
        self.equalizer.resetAll()
        self.item?.reset()
    }

    func update(_ item: AyuGramEqualizerItem, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors) -> ListViewItemNodeLayout {
        self.item = item
        let theme = item.data.theme
        let list = theme.list
        let locale = item.data.strings.baseLanguageCode
        let fontSize = item.data.fontSize.itemListBaseFontSize
        let adjacent = itemListNeighbors(item: item, topFacet: neighbors.previous?.base(ItemListNeighborFacet.self), bottomFacet: neighbors.next?.base(ItemListNeighborFacet.self))
        let insets = itemListNeighborsGroupedInsets(adjacent, params)
        let separatorHeight = UIScreenPixel
        let sideInset: CGFloat = 16.0
        let width = max(0.0, params.width - params.leftInset - params.rightInset)

        self.titleLabel.font = Font.regular(fontSize)
        self.titleLabel.textColor = list.itemPrimaryTextColor
        self.titleLabel.text = i18n("Ayu.VoiceFx.Bands", locale)
        self.resetButton.setTitle(i18n("Ayu.VoiceFx.Reset", locale), for: .normal)
        self.resetButton.setTitleColor(list.itemAccentColor, for: .normal)
        self.resetButton.titleLabel?.font = Font.regular(min(17.0, fontSize))
        let resetWidth = ceil(self.resetButton.sizeThatFits(CGSize(width: width, height: 44.0)).width) + 8.0
        let headerHeight: CGFloat = 44.0
        self.resetButton.frame = CGRect(x: params.leftInset + width - sideInset - resetWidth + 4.0, y: 0.0, width: resetWidth, height: headerHeight)
        self.resetButton.layer.cornerRadius = 12
        self.resetButton.pressBackgroundColor = list.itemHighlightedBackgroundColor
        self.titleLabel.frame = CGRect(x: params.leftInset + sideInset, y: 0.0, width: max(1.0, width - sideInset * 2.0 - resetWidth - 8.0), height: headerHeight)

        let equalizerHeight = AyuGramEqualizerView.preferredHeight
        self.equalizer.frame = CGRect(x: params.leftInset + 8.0, y: headerHeight + 4.0, width: max(0.0, width - 16.0), height: equalizerHeight)
        self.equalizer.configure(values: item.values, theme: theme, locale: locale, onChange: { [weak self] index, value in
            self?.item?.updated(index, value)
        }, onLiveChange: { [weak self] values in
            self?.updateReset(values: values)
        })
        self.updateReset(values: self.equalizer.currentValues)

        let height = headerHeight + 4.0 + equalizerHeight + 14.0
        let contentSize = CGSize(width: params.width, height: height)

        self.backgroundNode.backgroundColor = list.itemBlocksBackgroundColor
        self.topStripeNode.backgroundColor = list.itemBlocksSeparatorColor
        self.bottomStripeNode.backgroundColor = list.itemBlocksSeparatorColor
        let hasCorners = itemListHasRoundedBlockLayout(params)
        var hasTopCorners = false
        var hasBottomCorners = false
        switch adjacent.top {
        case .sameSection(false):
            self.topStripeNode.isHidden = true
        default:
            hasTopCorners = true
            self.topStripeNode.isHidden = hasCorners
        }
        let bottomStripeInset: CGFloat
        let bottomStripeOffset: CGFloat
        switch adjacent.bottom {
        case .sameSection(false):
            bottomStripeInset = params.leftInset + 16.0
            bottomStripeOffset = -separatorHeight
            self.bottomStripeNode.isHidden = false
        default:
            bottomStripeInset = 0.0
            bottomStripeOffset = 0.0
            hasBottomCorners = true
            self.bottomStripeNode.isHidden = hasCorners
        }
        self.maskNode.image = hasCorners ? PresentationResourcesItemList.cornersImage(theme, top: hasTopCorners, bottom: hasBottomCorners, glass: true) : nil
        self.backgroundNode.frame = CGRect(x: 0.0, y: -min(insets.top, separatorHeight), width: params.width, height: height + min(insets.top, separatorHeight) + min(insets.bottom, separatorHeight))
        self.maskNode.frame = self.backgroundNode.frame.insetBy(dx: params.leftInset, dy: 0.0)
        self.topStripeNode.frame = CGRect(x: 0.0, y: -min(insets.top, separatorHeight), width: params.width, height: separatorHeight)
        self.bottomStripeNode.frame = CGRect(x: bottomStripeInset, y: height + bottomStripeOffset, width: params.width - bottomStripeInset, height: separatorHeight)

        return ListViewItemNodeLayout(contentSize: contentSize, insets: insets)
    }

    private func updateReset(values: [Int32]) {
        let active = values.contains(where: { $0 != 0 })
        self.resetButton.isEnabled = active
        self.resetButton.alpha = active ? 1.0 : 0.0
    }

    override func animateInsertion(_ currentTimestamp: Double, duration: Double, options: ListViewItemAnimationOptions) {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.3)
    }

    override func animateRemoved(_ currentTimestamp: Double, duration: Double) {
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false)
    }
}

private final class AyuGramEqualizerBandElement: UIAccessibilityElement {
    var increment: (() -> Void)?
    var decrement: (() -> Void)?

    override func accessibilityIncrement() {
        self.increment?()
    }

    override func accessibilityDecrement() {
        self.decrement?()
    }
}

private final class AyuGramEqualizerView: UIView {
    static let valueRowHeight: CGFloat = 22.0
    static let trackHeight: CGFloat = 156.0
    static let frequencyRowHeight: CGFloat = 18.0
    static let preferredHeight: CGFloat = valueRowHeight + 14.0 + trackHeight + 14.0 + frequencyRowHeight

    private let count = AyuGramVoiceEffectsSettings.bandCount
    private let scaleWidth: CGFloat = 34.0
    private let zeroLine = CALayer()
    private let topLine = CALayer()
    private let bottomLine = CALayer()
    private var tracks: [CALayer] = []
    private var fills: [CALayer] = []
    private var knobs: [UIImageView] = []
    private var valueLabels: [UILabel] = []
    private var frequencyLabels: [UILabel] = []
    private var scaleLabels: [UILabel] = []
    private var elements: [AyuGramEqualizerBandElement] = []
    private var values: [Int32] = []
    private var committed: [Int32] = []
    private var activeIndex: Int?
    private var accentColor: UIColor = .systemBlue
    private var primaryColor: UIColor = .label
    private var secondaryColor: UIColor = .secondaryLabel
    private var locale = ""
    private var onChange: ((Int, Int32) -> Void)?
    private var onLiveChange: (([Int32]) -> Void)?
    private let haptic = UISelectionFeedbackGenerator()

    var currentValues: [Int32] {
        return self.values
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.backgroundColor = .clear
        self.disablesInteractiveTransitionGestureRecognizer = true
        for line in [self.topLine, self.bottomLine, self.zeroLine] {
            self.layer.addSublayer(line)
        }
        for _ in 0 ..< 3 {
            let label = UILabel()
            label.textAlignment = .right
            label.isAccessibilityElement = false
            self.scaleLabels.append(label)
            self.addSubview(label)
        }
        for _ in 0 ..< self.count {
            let track = CALayer()
            track.cornerRadius = 3.0
            self.layer.addSublayer(track)
            self.tracks.append(track)
            let fill = CALayer()
            fill.cornerRadius = 3.0
            self.layer.addSublayer(fill)
            self.fills.append(fill)
            let knob = UIImageView()
            knob.isUserInteractionEnabled = false
            self.addSubview(knob)
            self.knobs.append(knob)
            let value = UILabel()
            value.textAlignment = .center
            value.adjustsFontSizeToFitWidth = true
            value.minimumScaleFactor = 0.7
            value.isAccessibilityElement = false
            self.addSubview(value)
            self.valueLabels.append(value)
            let frequency = UILabel()
            frequency.textAlignment = .center
            frequency.adjustsFontSizeToFitWidth = true
            frequency.minimumScaleFactor = 0.7
            frequency.isAccessibilityElement = false
            self.addSubview(frequency)
            self.frequencyLabels.append(frequency)
            let element = AyuGramEqualizerBandElement(accessibilityContainer: self)
            element.accessibilityTraits = .adjustable
            self.elements.append(element)
        }
        for index in 0 ..< self.count {
            self.elements[index].increment = { [weak self] in
                self?.step(index, by: 1)
            }
            self.elements[index].decrement = { [weak self] in
                self?.step(index, by: -1)
            }
        }
        self.accessibilityElements = self.elements
        let gesture = UILongPressGestureRecognizer(target: self, action: #selector(self.handlePress(_:)))
        gesture.minimumPressDuration = 0.0
        self.addGestureRecognizer(gesture)
    }

    required init?(coder: NSCoder) {
        return nil
    }

    func configure(values: [Int32], theme: PresentationTheme, locale: String, onChange: @escaping (Int, Int32) -> Void, onLiveChange: @escaping ([Int32]) -> Void) {
        let list = theme.list
        self.accentColor = list.itemAccentColor
        self.primaryColor = list.itemPrimaryTextColor
        self.secondaryColor = list.itemSecondaryTextColor
        self.locale = locale
        self.onChange = onChange
        self.onLiveChange = onLiveChange
        let normalized = AyuGramVoiceEffectsSettings.normalizedBands(values)
        self.committed = normalized
        if self.activeIndex == nil {
            self.values = normalized
        }
        let knobImage = PresentationResourcesItemList.knobImage(theme)
        let trackColor = list.itemSecondaryTextColor.withAlphaComponent(0.16)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for index in 0 ..< self.count {
            self.knobs[index].image = knobImage
            self.tracks[index].backgroundColor = trackColor.cgColor
            self.fills[index].backgroundColor = self.accentColor.cgColor
        }
        self.zeroLine.backgroundColor = list.itemSecondaryTextColor.withAlphaComponent(0.35).cgColor
        self.topLine.backgroundColor = list.itemSecondaryTextColor.withAlphaComponent(0.12).cgColor
        self.bottomLine.backgroundColor = list.itemSecondaryTextColor.withAlphaComponent(0.12).cgColor
        CATransaction.commit()
        let scaleTexts = ["+12", "0", "−12"]
        for index in 0 ..< 3 {
            self.scaleLabels[index].text = scaleTexts[index]
            self.scaleLabels[index].font = UIFont.monospacedDigitSystemFont(ofSize: 11.0, weight: .regular)
            self.scaleLabels[index].textColor = self.secondaryColor
        }
        let frequencies = AyuGramVoiceEffectsSettings.bandFrequencies
        for index in 0 ..< self.count {
            let frequency = index < frequencies.count ? frequencies[index] : 0.0
            let text: String
            if frequency >= 1000.0 {
                let value = frequency / 1000.0
                text = i18n("Ayu.VoiceFx.KHz", locale, value == value.rounded() ? "\(Int(value))" : String(format: "%.1f", value))
            } else {
                text = i18n("Ayu.VoiceFx.Hz", locale, "\(Int(frequency))")
            }
            self.frequencyLabels[index].text = text
            self.frequencyLabels[index].font = Font.regular(12.0)
            self.frequencyLabels[index].textColor = self.secondaryColor
            self.elements[index].accessibilityLabel = text
        }
        self.setNeedsLayout()
        self.refresh()
    }

    func resetAll() {
        self.activeIndex = nil
        self.values = [Int32](repeating: 0, count: self.count)
        self.committed = self.values
        self.refresh()
    }

    private var trackTop: CGFloat {
        return AyuGramEqualizerView.valueRowHeight + 14.0
    }

    private func columnCenter(_ index: Int) -> CGFloat {
        let available = max(1.0, self.bounds.width - self.scaleWidth)
        let column = available / CGFloat(self.count)
        return self.scaleWidth + column * (CGFloat(index) + 0.5)
    }

    private func knobY(_ value: Int32) -> CGFloat {
        let clamped = CGFloat(AyuGramVoiceEffectsSettings.clampGain(value))
        return self.trackTop + AyuGramEqualizerView.trackHeight * (12.0 - clamped) / 24.0
    }

    private func value(at y: CGFloat) -> Int32 {
        let ratio = (y - self.trackTop) / AyuGramEqualizerView.trackHeight
        let raw = 12.0 - max(0.0, min(1.0, ratio)) * 24.0
        return AyuGramVoiceEffectsSettings.clampGain(Int32(raw.rounded()))
    }

    private func label(_ value: Int32) -> String {
        if value > 0 {
            return "+\(value)"
        } else if value < 0 {
            return "−\(-value)"
        }
        return "0"
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.refresh()
    }

    private func refresh() {
        guard self.values.count == self.count, self.bounds.width > 0.0 else {
            return
        }
        let top = self.trackTop
        let height = AyuGramEqualizerView.trackHeight
        let zero = top + height / 2.0
        let lineX = self.scaleWidth + 6.0
        let lineWidth = max(0.0, self.bounds.width - lineX - 6.0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.topLine.frame = CGRect(x: lineX, y: top, width: lineWidth, height: UIScreenPixel)
        self.bottomLine.frame = CGRect(x: lineX, y: top + height, width: lineWidth, height: UIScreenPixel)
        self.zeroLine.frame = CGRect(x: lineX, y: zero, width: lineWidth, height: max(UIScreenPixel, 1.0))
        let scaleYs = [top, zero, top + height]
        for index in 0 ..< 3 {
            self.scaleLabels[index].frame = CGRect(x: 0.0, y: scaleYs[index] - 8.0, width: self.scaleWidth - 4.0, height: 16.0)
        }
        let available = max(1.0, self.bounds.width - self.scaleWidth)
        let column = available / CGFloat(self.count)
        for index in 0 ..< self.count {
            let center = self.columnCenter(index)
            let value = self.values[index]
            let y = self.knobY(value)
            self.tracks[index].frame = CGRect(x: center - 3.0, y: top, width: 6.0, height: height)
            let fillTop = min(y, zero)
            let fillHeight = abs(y - zero)
            self.fills[index].frame = CGRect(x: center - 3.0, y: fillTop, width: 6.0, height: fillHeight)
            self.fills[index].isHidden = value == 0
            self.knobs[index].frame = CGRect(x: center - 20.0, y: y - 20.0, width: 40.0, height: 40.0)
            let valueLabel = self.valueLabels[index]
            valueLabel.text = self.label(value)
            valueLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 13.0, weight: value == 0 ? .regular : .semibold)
            valueLabel.textColor = self.activeIndex == index ? self.accentColor : (value == 0 ? self.secondaryColor : self.primaryColor)
            valueLabel.frame = CGRect(x: center - column / 2.0, y: 0.0, width: column, height: AyuGramEqualizerView.valueRowHeight)
            self.frequencyLabels[index].frame = CGRect(x: center - column / 2.0, y: top + height + 14.0, width: column, height: AyuGramEqualizerView.frequencyRowHeight)
            let element = self.elements[index]
            element.accessibilityValue = i18n("Ayu.VoiceFx.Gain.Value", self.locale, self.label(value))
            element.accessibilityFrameInContainerSpace = CGRect(x: center - column / 2.0, y: 0.0, width: column, height: self.bounds.height)
        }
        CATransaction.commit()
    }

    private func step(_ index: Int, by delta: Int32) {
        guard index >= 0 && index < self.values.count else {
            return
        }
        let updated = AyuGramVoiceEffectsSettings.clampGain(self.values[index] + delta)
        if updated == self.values[index] {
            return
        }
        self.values[index] = updated
        self.committed[index] = updated
        self.refresh()
        self.onLiveChange?(self.values)
        self.onChange?(index, updated)
    }

    private func nearestColumn(_ x: CGFloat) -> Int {
        let available = max(1.0, self.bounds.width - self.scaleWidth)
        let column = available / CGFloat(self.count)
        let index = Int(floor((x - self.scaleWidth) / column))
        return max(0, min(self.count - 1, index))
    }

    @objc private func handlePress(_ gesture: UILongPressGestureRecognizer) {
        let location = gesture.location(in: self)
        switch gesture.state {
        case .began:
            let index = self.nearestColumn(location.x)
            self.activeIndex = index
            self.haptic.prepare()
            self.apply(self.value(at: location.y), index: index)
        case .changed:
            if let index = self.activeIndex {
                self.apply(self.value(at: location.y), index: index)
            }
        case .ended:
            if let index = self.activeIndex {
                self.apply(self.value(at: location.y), index: index)
                self.activeIndex = nil
                self.refresh()
                if index < self.committed.count && self.values[index] != self.committed[index] {
                    self.committed[index] = self.values[index]
                    self.onChange?(index, self.values[index])
                }
            }
        case .cancelled, .failed:
            self.activeIndex = nil
            if self.committed.count == self.count {
                self.values = self.committed
            }
            self.refresh()
            self.onLiveChange?(self.values)
        default:
            break
        }
    }

    private func apply(_ value: Int32, index: Int) {
        guard index >= 0 && index < self.values.count else {
            return
        }
        if self.values[index] != value {
            self.values[index] = value
            self.haptic.selectionChanged()
            self.onLiveChange?(self.values)
        }
        self.refresh()
    }
}
