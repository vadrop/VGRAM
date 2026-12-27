import Foundation
import UIKit
import UIKit.UIGestureRecognizerSubclass
import MapKit
import Display
import SwiftSignalKit
import TelegramPresentationData
import ItemListUI
import SGSimpleSettings
import SGStrings

class AyuGramSettingsPreviewItem: ListViewItem, ItemListItem {
    let data: ItemListPresentationData
    let sectionId: ItemListSectionId
    var isAlwaysPlain: Bool { true }

    init(data: ItemListPresentationData, sectionId: ItemListSectionId) {
        self.data = data
        self.sectionId = sectionId
    }

    func makePreviewNode() -> AyuGramSettingsPreviewNode {
        preconditionFailure()
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        Queue.mainQueue().async {
            let node = self.makePreviewNode()
            let layout = node.updatePreview(self, params: params)
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            completion(node, { (nil, { _ in }) })
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let node = node() as? AyuGramSettingsPreviewNode else {
                return
            }
            completion(node.updatePreview(self, params: params), { _ in })
        }
    }
}

class AyuGramSettingsPreviewNode: ListViewItemNode {
    let card = UIView()

    init() {
        super.init(layerBacked: false)
        self.card.clipsToBounds = true
        self.card.layer.cornerRadius = 20.0
        self.card.layer.cornerCurve = .continuous
        self.view.addSubview(self.card)
    }

    func layoutCard(_ item: AyuGramSettingsPreviewItem, width: CGFloat) -> CGFloat {
        return 0.0
    }

    func updatePreview(_ item: AyuGramSettingsPreviewItem, params: ListViewItemLayoutParams) -> ListViewItemNodeLayout {
        let width = max(160.0, params.width - params.leftInset - params.rightInset - 32.0)
        let height = self.layoutCard(item, width: width)
        self.card.frame = CGRect(x: params.leftInset + 16.0, y: 12.0, width: width, height: height)
        return ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: height + 24.0), insets: .zero)
    }
}

private func ayuPreviewTextHeight(_ text: String, font: UIFont, width: CGFloat) -> CGFloat {
    if text.isEmpty {
        return 0.0
    }
    let rect = (text as NSString).boundingRect(with: CGSize(width: max(1.0, width), height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: [.font: font], context: nil)
    return ceil(rect.height)
}

final class AyuGramBioPreviewItem: AyuGramSettingsPreviewItem {
    let ayuBio: String?
    let telegramBio: String?

    init(data: ItemListPresentationData, ayuBio: String?, telegramBio: String?, sectionId: ItemListSectionId) {
        self.ayuBio = ayuBio
        self.telegramBio = telegramBio
        super.init(data: data, sectionId: sectionId)
    }

    override func makePreviewNode() -> AyuGramSettingsPreviewNode {
        return AyuGramBioPreviewNode()
    }
}

private final class AyuGramBioPreviewNode: AyuGramSettingsPreviewNode {
    private let label = UILabel()
    private let text = UILabel()
    private let separator = UIView()
    private let button = VGSettingsPressButton(frame: .zero)
    private var showsTelegram = false
    private var lastItem: AyuGramBioPreviewItem?
    private var lastWidth: CGFloat = 0.0

    override init() {
        super.init()
        self.label.font = ayuUIFont(14.0)
        self.text.font = ayuUIFont(17.0)
        self.text.numberOfLines = 0
        self.button.contentHorizontalAlignment = .leading
        self.button.titleLabel?.font = ayuUIFont(17.0)
        self.button.titleLabel?.numberOfLines = 2
        self.button.addTarget(self, action: #selector(self.buttonPressed), for: .touchUpInside)
        self.card.addSubview(self.label)
        self.card.addSubview(self.text)
        self.card.addSubview(self.separator)
        self.card.addSubview(self.button)
    }

    @objc private func buttonPressed() {
        guard let item = self.lastItem else {
            return
        }
        self.showsTelegram = !self.showsTelegram
        UIView.transition(with: self.card, duration: 0.2, options: .transitionCrossDissolve, animations: {
            let _ = self.layoutCard(item, width: self.lastWidth)
        })
    }

    private static func clean(_ value: String?) -> String? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
            return nil
        }
        return value
    }

    override func layoutCard(_ item: AyuGramSettingsPreviewItem, width: CGFloat) -> CGFloat {
        guard let item = item as? AyuGramBioPreviewItem else {
            return 0.0
        }
        self.lastItem = item
        self.lastWidth = width
        let theme = item.data.theme
        let locale = item.data.strings.baseLanguageCode
        let ayu = AyuGramBioPreviewNode.clean(item.ayuBio)
        let telegram = AyuGramBioPreviewNode.clean(item.telegramBio)
        var canSwitch = false
        if let ayu, let telegram, ayu != telegram {
            canSwitch = true
        }
        if !canSwitch {
            self.showsTelegram = false
        }
        let shown: String? = canSwitch ? (self.showsTelegram ? telegram : ayu) : (ayu ?? telegram)

        self.card.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.label.text = item.data.strings.Profile_About
        self.label.textColor = theme.list.itemPrimaryTextColor
        self.text.text = shown ?? i18n("Ayu.ProfileExtras.BioPlaceholder", locale)
        self.text.textColor = shown == nil ? theme.list.itemSecondaryTextColor : theme.list.itemPrimaryTextColor
        self.separator.backgroundColor = theme.list.itemBlocksSeparatorColor
        self.button.setTitle(i18n(self.showsTelegram ? "Ayu.Bio.ShowAyuGram" : "Ayu.Bio.ShowTelegram", locale), for: .normal)
        self.button.setTitleColor(theme.list.itemAccentColor, for: .normal)
        self.button.setTitleColor(theme.list.itemAccentColor, for: .highlighted)
        self.button.layer.cornerRadius = 12
        self.button.pressBackgroundColor = theme.list.itemHighlightedBackgroundColor
        self.button.isHidden = !canSwitch
        self.separator.isHidden = !canSwitch

        let inset: CGFloat = 16.0
        let contentWidth = max(1.0, width - inset * 2.0)
        let textFont = ayuUIFont(17.0)
        var textHeight = ayuPreviewTextHeight(self.text.text ?? "", font: textFont, width: contentWidth)
        if canSwitch {
            textHeight = max(ayuPreviewTextHeight(ayu ?? "", font: textFont, width: contentWidth), ayuPreviewTextHeight(telegram ?? "", font: textFont, width: contentWidth))
        }
        var y: CGFloat = 10.0
        self.label.frame = CGRect(x: inset, y: y, width: contentWidth, height: 18.0)
        y += 20.0
        self.text.frame = CGRect(x: inset, y: y, width: contentWidth, height: textHeight)
        y += textHeight + 11.0
        if canSwitch {
            self.separator.frame = CGRect(x: inset, y: y, width: width - inset, height: UIScreenPixel)
            let buttonFont = ayuUIFont(17.0)
            let buttonHeight = max(ayuPreviewTextHeight(i18n("Ayu.Bio.ShowAyuGram", locale), font: buttonFont, width: contentWidth), ayuPreviewTextHeight(i18n("Ayu.Bio.ShowTelegram", locale), font: buttonFont, width: contentWidth))
            self.button.frame = CGRect(x: inset, y: y, width: contentWidth, height: buttonHeight + 22.0)
            y += buttonHeight + 22.0
        }
        return y
    }
}

final class AyuGramFakeLocationPreviewItem: AyuGramSettingsPreviewItem {
    let point: AyuGramFakeLocation.Point?
    let enabled: Bool

    init(data: ItemListPresentationData, point: AyuGramFakeLocation.Point?, enabled: Bool, sectionId: ItemListSectionId) {
        self.point = point
        self.enabled = enabled
        super.init(data: data, sectionId: sectionId)
    }

    override func makePreviewNode() -> AyuGramSettingsPreviewNode {
        return AyuGramFakeLocationPreviewNode()
    }
}

private struct AyuGramMapSnapshotKey: Equatable {
    let latitude: Double
    let longitude: Double
    let dark: Bool
    let size: CGSize
}

private final class AyuGramFakeLocationPreviewNode: AyuGramSettingsPreviewNode {
    private let mapView = UIImageView()
    private let ring = UIView()
    private let dot = UIView()
    private let plate = UIVisualEffectView(effect: UIBlurEffect(style: .systemMaterial))
    private let plateIcon = UIImageView()
    private let plateTitle = UILabel()
    private let plateSubtitle = UILabel()
    private let emptyIcon = UIImageView()
    private let emptyText = UILabel()
    private var snapshotter: MKMapSnapshotter?
    private var snapshotKey: AyuGramMapSnapshotKey?

    override init() {
        super.init()
        self.card.isUserInteractionEnabled = false
        self.mapView.contentMode = .scaleAspectFill
        self.mapView.clipsToBounds = true
        self.ring.layer.borderWidth = 2.0
        self.dot.layer.borderWidth = 3.0
        self.dot.layer.borderColor = UIColor.white.cgColor
        self.dot.layer.shadowColor = UIColor.black.cgColor
        self.dot.layer.shadowOpacity = 0.25
        self.dot.layer.shadowRadius = 3.0
        self.dot.layer.shadowOffset = CGSize(width: 0.0, height: 1.0)
        self.plate.layer.cornerRadius = 14.0
        self.plate.layer.cornerCurve = .continuous
        self.plate.clipsToBounds = true
        self.plateIcon.contentMode = .scaleAspectFit
        self.plateTitle.font = ayuUIFont(14.0, .semibold)
        self.plateSubtitle.font = ayuUIFont(12.0)
        self.plateSubtitle.lineBreakMode = .byTruncatingTail
        self.emptyIcon.contentMode = .scaleAspectFit
        self.emptyText.font = ayuUIFont(14.0)
        self.emptyText.numberOfLines = 0
        self.emptyText.textAlignment = .center
        self.card.addSubview(self.mapView)
        self.card.addSubview(self.ring)
        self.card.addSubview(self.dot)
        self.card.addSubview(self.plate)
        self.plate.contentView.addSubview(self.plateIcon)
        self.plate.contentView.addSubview(self.plateTitle)
        self.plate.contentView.addSubview(self.plateSubtitle)
        self.card.addSubview(self.emptyIcon)
        self.card.addSubview(self.emptyText)
    }

    deinit {
        self.snapshotter?.cancel()
    }

    private func loadSnapshot(point: AyuGramFakeLocation.Point, dark: Bool, size: CGSize) {
        let key = AyuGramMapSnapshotKey(latitude: point.latitude, longitude: point.longitude, dark: dark, size: size)
        if self.snapshotKey == key {
            return
        }
        self.snapshotKey = key
        self.snapshotter?.cancel()
        let options = MKMapSnapshotter.Options()
        options.region = MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude), latitudinalMeters: 900.0, longitudinalMeters: 900.0)
        options.mapType = .standard
        options.pointOfInterestFilter = .excludingAll
        options.size = size
        options.scale = UIScreen.main.scale
        options.traitCollection = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        let snapshotter = MKMapSnapshotter(options: options)
        self.snapshotter = snapshotter
        snapshotter.start(with: DispatchQueue.main, completionHandler: { [weak self] result, _ in
            guard let self, self.snapshotKey == key, let image = result?.image else {
                return
            }
            UIView.transition(with: self.mapView, duration: 0.2, options: .transitionCrossDissolve, animations: {
                self.mapView.image = image
            })
        })
    }

    override func layoutCard(_ item: AyuGramSettingsPreviewItem, width: CGFloat) -> CGFloat {
        guard let item = item as? AyuGramFakeLocationPreviewItem else {
            return 0.0
        }
        let theme = item.data.theme
        let locale = item.data.strings.baseLanguageCode
        let height: CGFloat = 176.0
        let size = CGSize(width: width, height: height)
        self.card.backgroundColor = theme.list.itemBlocksBackgroundColor

        guard let point = item.point else {
            self.snapshotter?.cancel()
            self.snapshotter = nil
            self.snapshotKey = nil
            self.mapView.image = nil
            for view in [self.mapView, self.ring, self.dot, self.plate] as [UIView] {
                view.isHidden = true
            }
            self.emptyIcon.isHidden = false
            self.emptyText.isHidden = false
            self.emptyIcon.image = UIImage(systemName: "mappin.slash", withConfiguration: UIImage.SymbolConfiguration(pointSize: 30.0, weight: .regular))
            self.emptyIcon.tintColor = theme.list.itemSecondaryTextColor
            self.emptyText.text = i18n("Ayu.Preview.FakeLocationNone", locale)
            self.emptyText.textColor = theme.list.itemSecondaryTextColor
            self.emptyIcon.frame = CGRect(x: (width - 40.0) / 2.0, y: 44.0, width: 40.0, height: 40.0)
            let textHeight = ayuPreviewTextHeight(self.emptyText.text ?? "", font: self.emptyText.font, width: width - 48.0)
            self.emptyText.frame = CGRect(x: 24.0, y: 96.0, width: width - 48.0, height: textHeight)
            return height
        }

        self.emptyIcon.isHidden = true
        self.emptyText.isHidden = true
        for view in [self.mapView, self.ring, self.dot, self.plate] as [UIView] {
            view.isHidden = false
        }
        self.mapView.frame = CGRect(origin: .zero, size: size)
        self.loadSnapshot(point: point, dark: theme.overallDarkAppearance, size: size)

        let accent = item.enabled ? UIColor(rgb: 0x34C759) : theme.list.itemSecondaryTextColor
        let center = CGPoint(x: width / 2.0, y: height / 2.0 - 18.0)
        let ringSize: CGFloat = 54.0
        self.ring.frame = CGRect(x: center.x - ringSize / 2.0, y: center.y - ringSize / 2.0, width: ringSize, height: ringSize)
        self.ring.layer.cornerRadius = ringSize / 2.0
        self.ring.backgroundColor = accent.withAlphaComponent(0.18)
        self.ring.layer.borderColor = accent.withAlphaComponent(0.45).cgColor
        let dotSize: CGFloat = 20.0
        self.dot.frame = CGRect(x: center.x - dotSize / 2.0, y: center.y - dotSize / 2.0, width: dotSize, height: dotSize)
        self.dot.layer.cornerRadius = dotSize / 2.0
        self.dot.backgroundColor = accent
        self.mapView.alpha = item.enabled ? 1.0 : 0.55

        self.plateIcon.image = UIImage(systemName: item.enabled ? "location.fill" : "location.slash.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15.0, weight: .semibold))
        self.plateIcon.tintColor = accent
        self.plateTitle.text = i18n(item.enabled ? "Ayu.Preview.FakeLocationHere" : "Ayu.Preview.FakeLocationReal", locale)
        self.plateTitle.textColor = theme.list.itemPrimaryTextColor
        let title = point.title.trimmingCharacters(in: .whitespacesAndNewlines)
        self.plateSubtitle.text = title.isEmpty ? AyuGramFakeLocation.coordinateText(point) : title
        self.plateSubtitle.textColor = theme.list.itemSecondaryTextColor
        let plateHeight: CGFloat = 46.0
        let plateFrame = CGRect(x: 10.0, y: height - plateHeight - 10.0, width: width - 20.0, height: plateHeight)
        self.plate.frame = plateFrame
        self.plateIcon.frame = CGRect(x: 12.0, y: (plateHeight - 20.0) / 2.0, width: 20.0, height: 20.0)
        self.plateTitle.frame = CGRect(x: 42.0, y: 6.0, width: plateFrame.width - 54.0, height: 18.0)
        self.plateSubtitle.frame = CGRect(x: 42.0, y: 24.0, width: plateFrame.width - 54.0, height: 16.0)
        return height
    }
}

final class AyuGramFloatingPreviewItem: AyuGramSettingsPreviewItem {
    let corner: AyuGramFloatingCorner
    let select: (AyuGramFloatingCorner) -> Void

    init(data: ItemListPresentationData, corner: AyuGramFloatingCorner, select: @escaping (AyuGramFloatingCorner) -> Void, sectionId: ItemListSectionId) {
        self.corner = corner
        self.select = select
        super.init(data: data, sectionId: sectionId)
    }

    override func makePreviewNode() -> AyuGramSettingsPreviewNode {
        return AyuGramFloatingPreviewNode()
    }
}

/// The existing tap recognizer also reports the brief touch-down presentation.
/// Do not add a competing gesture or change how UIKit recognizes selection.
private final class VGPreviewPressTap: UITapGestureRecognizer {
    var pressChanged: ((Bool) -> Void)?
    private var start: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        if touches.count == 1, start == nil, let touch = touches.first, self.state == .possible {
            start = touch.location(in: self.view)
            pressChanged?(true)
        }
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesMoved(touches, with: event)
        if let start, let point = touches.first?.location(in: self.view),
           hypot(point.x - start.x, point.y - start.y) > 10 {
            pressChanged?(false)
        }
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        pressChanged?(false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        pressChanged?(false)
    }

    override func reset() {
        super.reset()
        start = nil
        pressChanged?(false)
    }
}

private final class AyuGramFloatingPreviewNode: AyuGramSettingsPreviewNode {
    private let screen = UIView()
    private var rows: [(avatar: UIView, title: UIView, text: UIView)] = []
    private let ghost = CAShapeLayer()
    private var targets: [UIView] = []
    private let bubble = UIView()
    private let bubbleLabel = UILabel()
    private let badge = UILabel()
    private var corner: AyuGramFloatingCorner?
    private var select: ((AyuGramFloatingCorner) -> Void)?
    private var normalBackground: UIColor = .clear
    private var highlightedBackground: UIColor = .clear
    private var previewPressed = false

    override init() {
        super.init()
        self.screen.layer.cornerRadius = 18.0
        self.screen.layer.cornerCurve = .continuous
        self.screen.layer.borderWidth = 1.0
        self.screen.clipsToBounds = true
        self.card.addSubview(self.screen)
        for _ in 0 ..< 5 {
            let avatar = UIView()
            avatar.layer.cornerRadius = 8.0
            let title = UIView()
            title.layer.cornerRadius = 2.5
            let text = UIView()
            text.layer.cornerRadius = 2.5
            self.screen.addSubview(avatar)
            self.screen.addSubview(title)
            self.screen.addSubview(text)
            self.rows.append((avatar, title, text))
        }
        self.ghost.fillColor = nil
        self.ghost.lineWidth = 1.5
        self.ghost.lineDashPattern = [4, 3]
        self.screen.layer.addSublayer(self.ghost)
        for _ in AyuGramFloatingCorner.allCases {
            let target = UIView()
            target.layer.cornerRadius = 15.0
            target.layer.borderWidth = 1.5
            self.screen.addSubview(target)
            self.targets.append(target)
        }
        self.bubble.layer.cornerRadius = 15.0
        self.bubble.layer.shadowColor = UIColor.black.cgColor
        self.bubble.layer.shadowOpacity = 0.25
        self.bubble.layer.shadowRadius = 4.0
        self.bubble.layer.shadowOffset = CGSize(width: 0.0, height: 2.0)
        self.bubbleLabel.font = ayuUIFont(13.0, .bold)
        self.bubbleLabel.textColor = .white
        self.bubbleLabel.textAlignment = .center
        self.bubbleLabel.text = "D"
        self.bubble.addSubview(self.bubbleLabel)
        self.badge.font = ayuUIFont(9.0, .bold)
        self.badge.textColor = .white
        self.badge.textAlignment = .center
        self.badge.text = "3"
        self.badge.backgroundColor = UIColor(rgb: 0xFF3B30)
        self.badge.layer.cornerRadius = 7.0
        self.badge.clipsToBounds = true
        self.bubble.addSubview(self.badge)
        self.screen.addSubview(self.bubble)
        let tap = VGPreviewPressTap(target: self, action: #selector(self.tapped(_:)))
        tap.pressChanged = { [weak self] pressed in
            guard let self else { return }
            self.previewPressed = pressed
            self.card.backgroundColor = pressed ? self.highlightedBackground : self.normalBackground
        }
        self.card.addGestureRecognizer(tap)
    }

    override func didExitHierarchy() {
        super.didExitHierarchy()
        self.previewPressed = false
        self.card.backgroundColor = self.normalBackground
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        let location = recognizer.location(in: self.screen)
        let left = location.x < self.screen.bounds.width / 2.0
        let top = location.y < self.screen.bounds.height / 2.0
        let corner: AyuGramFloatingCorner
        switch (top, left) {
        case (true, true):
            corner = .topLeft
        case (true, false):
            corner = .topRight
        case (false, true):
            corner = .bottomLeft
        case (false, false):
            corner = .bottomRight
        }
        if corner != self.corner {
            self.select?(corner)
        }
    }

    private func center(for corner: AyuGramFloatingCorner, size: CGSize) -> CGPoint {
        let radius: CGFloat = 15.0
        let x = corner.isLeft ? 6.0 + radius : size.width - 6.0 - radius
        let y = corner.isTop ? 26.0 + radius : size.height - 18.0 - radius
        return CGPoint(x: x, y: y)
    }

    override func layoutCard(_ item: AyuGramSettingsPreviewItem, width: CGFloat) -> CGFloat {
        guard let item = item as? AyuGramFloatingPreviewItem else {
            return 0.0
        }
        self.select = item.select
        let theme = item.data.theme
        let accent = theme.list.itemAccentColor
        let height: CGFloat = 224.0
        self.normalBackground = theme.list.itemBlocksBackgroundColor
        self.highlightedBackground = theme.list.itemHighlightedBackgroundColor
        self.card.backgroundColor = self.previewPressed ? self.highlightedBackground : self.normalBackground

        let screenSize = CGSize(width: min(width - 40.0, 132.0), height: 200.0)
        self.screen.frame = CGRect(x: floor((width - screenSize.width) / 2.0), y: 12.0, width: screenSize.width, height: screenSize.height)
        self.screen.backgroundColor = theme.chatList.backgroundColor
        self.screen.layer.borderColor = theme.list.itemBlocksSeparatorColor.cgColor

        let placeholder = theme.list.itemSecondaryTextColor.withAlphaComponent(0.25)
        for (index, row) in self.rows.enumerated() {
            let y = 24.0 + CGFloat(index) * 32.0
            row.avatar.frame = CGRect(x: 8.0, y: y, width: 16.0, height: 16.0)
            row.avatar.backgroundColor = placeholder
            row.title.frame = CGRect(x: 30.0, y: y + 2.0, width: screenSize.width * 0.42, height: 5.0)
            row.title.backgroundColor = placeholder
            row.text.frame = CGRect(x: 30.0, y: y + 10.0, width: screenSize.width - 44.0, height: 5.0)
            row.text.backgroundColor = placeholder.withAlphaComponent(0.15)
        }

        let ghostFrame = CGRect(x: 18.0, y: 46.0, width: screenSize.width - 36.0, height: 96.0)
        self.ghost.frame = CGRect(origin: .zero, size: screenSize)
        self.ghost.path = UIBezierPath(roundedRect: ghostFrame, cornerRadius: 10.0).cgPath
        self.ghost.strokeColor = theme.list.itemSecondaryTextColor.withAlphaComponent(0.45).cgColor

        for (index, corner) in AyuGramFloatingCorner.allCases.enumerated() {
            let target = self.targets[index]
            let center = self.center(for: corner, size: screenSize)
            target.frame = CGRect(x: center.x - 15.0, y: center.y - 15.0, width: 30.0, height: 30.0)
            target.layer.borderColor = accent.withAlphaComponent(0.35).cgColor
            target.isHidden = corner == item.corner
        }

        self.bubble.bounds = CGRect(x: 0.0, y: 0.0, width: 30.0, height: 30.0)
        self.bubble.backgroundColor = accent
        self.bubbleLabel.frame = self.bubble.bounds
        self.badge.frame = CGRect(x: 19.0, y: -4.0, width: 14.0, height: 14.0)
        let center = self.center(for: item.corner, size: screenSize)
        if let previous = self.corner, previous != item.corner {
            UIView.animate(withDuration: 0.4, delay: 0.0, usingSpringWithDamping: 0.75, initialSpringVelocity: 0.0, options: [], animations: {
                self.bubble.center = center
            })
        } else {
            self.bubble.center = center
        }
        self.corner = item.corner
        return height
    }
}
