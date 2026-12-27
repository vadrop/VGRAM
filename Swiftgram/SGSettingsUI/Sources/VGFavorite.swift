import Foundation
import UIKit
import Display
import ItemListUI
import AccountContext
import TelegramPresentationData
import AsyncDisplayKit

struct VGFavorite {
    let id: String
    let title: String
    let section: String

    init(_ id: String, _ title: String, _ section: String) {
        self.id = id
        self.title = title
        self.section = section
    }

    private static let key = "vadogram.quickPins"
    private static let labels = "vadogram.quickPinLabels"

    static var ids: [String] {
        UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func saved(_ id: String) -> VGFavorite? {
        guard let entry = UserDefaults.standard.dictionary(forKey: labels)?[id] as? [String], entry.count == 2 else { return nil }
        return VGFavorite(id, entry[0], entry[1])
    }

    @discardableResult func toggle() -> Bool {
        let defaults = UserDefaults.standard
        var ids = Self.ids
        var labels = defaults.dictionary(forKey: Self.labels) as? [String: [String]] ?? [:]
        let adding = !ids.contains(id)
        vgCheckpoint()
        ids.removeAll { $0 == id }
        if adding {
            ids.insert(id, at: 0)
            labels[id] = [title, section]
        } else {
            labels.removeValue(forKey: id)
        }
        defaults.set(labels, forKey: Self.labels)
        defaults.set(ids, forKey: Self.key)
        vadoGramNotifySettingsChanged()
        return adding
    }

    func rowAction(ru: Bool) -> VGRowFavoriteAction {
        return VGRowFavoriteAction(id: id, name: {
            if Self.ids.contains(id) {
                return ru ? "Убрать из избранного" : "Remove from favorites"
            } else {
                return ru ? "В избранное" : "Add to favorites"
            }
        }, isPinned: {
            return Self.ids.contains(id)
        }, toggle: {
            let added = self.toggle()
            UISelectionFeedbackGenerator().selectionChanged()
            UIAccessibility.post(notification: .announcement, argument: added ? (ru ? "Добавлено в избранное" : "Added to favorites") : (ru ? "Убрано из избранного" : "Removed from favorites"))
        })
    }

    func toggle(in view: UIView, ru: Bool) {
        let added = toggle()
        UISelectionFeedbackGenerator().selectionChanged()
        let message = added ? (ru ? "Добавлено в избранное" : "Added to favorites") : (ru ? "Убрано из избранного" : "Removed from favorites")
        let label = UILabel()
        label.text = message
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.textColor = .white
        label.backgroundColor = UIColor(white: 0.10, alpha: 0.96)
        label.textAlignment = .center
        label.layer.cornerRadius = 16
        label.clipsToBounds = true
        label.numberOfLines = 0
        let width = min(view.bounds.width - 32, label.intrinsicContentSize.width + 32)
        let height = label.sizeThatFits(CGSize(width: max(1, width - 10), height: 200)).height + 20
        let top = view.safeAreaInsets.top + 54
        label.frame = CGRect(x: (view.bounds.width - width) / 2, y: top, width: width, height: height)
        view.addSubview(label)
        UIAccessibility.post(notification: .announcement, argument: message)
        UIView.animate(withDuration: 0.22, delay: 1.1, options: [], animations: { label.alpha = 0 }, completion: { _ in label.removeFromSuperview() })
    }
}

// Keep controllers and account-specific actions out of UserDefaults. Resolve
// a gesture against the current visible nodes, never a recycled row's old index.
final class VGFavoritePress: UILongPressGestureRecognizer, UIGestureRecognizerDelegate {
    private var targetAtPoint: ((VGFavoritePress) -> VGFavorite?)?
    private var show: ((VGFavorite) -> Void)?
    private var candidate: VGFavorite?

    static func attach(to view: UIView, target: @escaping (VGFavoritePress) -> VGFavorite?, show: @escaping (VGFavorite) -> Void) {
        let press = VGFavoritePress(target: nil, action: nil)
        press.minimumPressDuration = 0.52
        press.targetAtPoint = target
        press.show = show
        press.delegate = press
        press.addTarget(press, action: #selector(pressed))
        view.addGestureRecognizer(press)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        candidate = targetAtPoint?(self)
        return candidate != nil
    }

    @objc private func pressed() {
        if state == .began, let candidate {
            show?(candidate)
        }
    }
}

final class VGFavoriteList {
    private var rows: [VGFavorite?] = []
    private var focusIndex: Int?
    private let focus: String?
    private var installed = false
    init(_ focus: String? = nil) { self.focus = focus }

    func update(_ rows: [VGFavorite?]) -> ListViewScrollToItem? {
        self.rows = rows
        guard let focus, focusIndex == nil, let index = rows.firstIndex(where: { $0?.id == focus }) else { return nil }
        focusIndex = index
        return ListViewScrollToItem(index: index, position: .center(.top), animated: false, curve: .Default(duration: 0.0), directionHint: .Up)
    }

    func install(on controller: ItemListController, context: AccountContext) {
        let previous = controller.didAppear
        controller.didAppear = { [weak controller] firstTime in
            previous?(firstTime)
            guard let controller, !self.installed else { return }
            self.installed = true
            VGFavoritePress.attach(to: controller.view, target: { [weak controller] press in
                var result: VGFavorite?
                controller?.forEachItemNode { node in
                    guard let index = node.index, self.rows.indices.contains(index), node.isNodeLoaded,
                          node.bounds.contains(press.location(in: node.view)) else { return }
                    // Help rows own their hold. Their expanded details contain the
                    // explicit star button, and their Actions rotor exposes it too.
                    if vgRowHasDescriptionGesture(node.view) { return }
                    result = self.rows[index]
                }
                return result
            }, show: { [weak controller] item in
                guard let controller else { return }
                let ru = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode.hasPrefix("ru") }
                item.toggle(in: controller.view, ru: ru)
            })
            if let index = self.focusIndex {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak controller] in
                    controller?.forEachItemNode { node in
                        guard node.index == index else { return }
                        let point = CGPoint(x: node.bounds.midX, y: node.bounds.midY)
                        node.setHighlighted(true, at: point, animated: true)
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.85) { [weak node] in
                            node?.setHighlighted(false, at: point, animated: true)
                        }
                    }
                }
            }
        }
    }
}
