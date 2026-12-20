import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ComponentFlow
import ViewControllerComponent
import MultilineTextComponent
import BalancedTextComponent
import PlainButtonComponent
import TelegramStringFormatting
import GiftItemComponent
import GiftLoadingShimmerView
import EdgeEffect
import GlassBackgroundComponent

public final class GiftStoreCatalogConfiguration {
    public let title: String
    public let placeholder: String
    public let emptyText: String
    public let manageTitle: String
    public let subtitle: (Int) -> String
    public let queryAction: (String, [StarGift.Gift]) -> String?
    public let submit: (String, [StarGift.Gift], @escaping () -> ViewController?) -> Void
    public let makePicker: (StarGift.Gift) -> GiftStoreFakePicker
    public let manage: (@escaping () -> ViewController?) -> Void

    public init(
        title: String,
        placeholder: String,
        emptyText: String,
        manageTitle: String,
        subtitle: @escaping (Int) -> String,
        queryAction: @escaping (String, [StarGift.Gift]) -> String?,
        submit: @escaping (String, [StarGift.Gift], @escaping () -> ViewController?) -> Void,
        makePicker: @escaping (StarGift.Gift) -> GiftStoreFakePicker,
        manage: @escaping (@escaping () -> ViewController?) -> Void
    ) {
        self.title = title
        self.placeholder = placeholder
        self.emptyText = emptyText
        self.manageTitle = manageTitle
        self.subtitle = subtitle
        self.queryAction = queryAction
        self.submit = submit
        self.makePicker = makePicker
        self.manage = manage
    }
}

private func giftCatalogSearchKey(_ value: String) -> String {
    let folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil).lowercased()
    return String(String.UnicodeScalarView(folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
}

private func giftCatalogNamePart(_ query: String) -> String {
    let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.contains("/") {
        return ""
    }
    if let hashIndex = trimmed.lastIndex(of: "#") {
        return String(trimmed[..<hashIndex])
    }
    return trimmed
}

private final class GiftStoreCatalogSearchView: UIView, UITextFieldDelegate {
    let backgroundView = GlassBackgroundView()
    let iconView = UIImageView()
    let textField = UITextField()
    let clearButton = UIButton(type: .system)

    var textUpdated: ((String) -> Void)?
    var submitted: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.addSubview(self.backgroundView)
        self.iconView.contentMode = .center
        self.iconView.isUserInteractionEnabled = false
        self.backgroundView.contentView.addSubview(self.iconView)
        self.textField.autocorrectionType = .no
        self.textField.autocapitalizationType = .none
        self.textField.spellCheckingType = .no
        self.textField.returnKeyType = .search
        self.textField.enablesReturnKeyAutomatically = false
        self.textField.clearButtonMode = .never
        self.textField.font = Font.regular(17.0)
        self.textField.delegate = self
        self.textField.addTarget(self, action: #selector(self.editingChanged), for: .editingChanged)
        self.backgroundView.contentView.addSubview(self.textField)
        self.clearButton.addTarget(self, action: #selector(self.clearPressed), for: .touchUpInside)
        self.clearButton.isHidden = true
        self.backgroundView.contentView.addSubview(self.clearButton)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func editingChanged() {
        self.clearButton.isHidden = (self.textField.text ?? "").isEmpty
        self.textUpdated?(self.textField.text ?? "")
    }

    @objc private func clearPressed() {
        self.textField.text = ""
        self.clearButton.isHidden = true
        self.textUpdated?("")
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        self.submitted?()
        return false
    }

    func update(size: CGSize, theme: PresentationTheme, placeholder: String) {
        let iconColor = theme.rootController.navigationSearchBar.inputIconColor
        let symbol = UIImage.SymbolConfiguration(pointSize: 16.0, weight: .medium)
        self.iconView.image = UIImage(systemName: "magnifyingglass", withConfiguration: symbol)?.withRenderingMode(.alwaysTemplate)
        self.iconView.tintColor = iconColor
        self.clearButton.setImage(UIImage(systemName: "xmark.circle.fill", withConfiguration: symbol)?.withRenderingMode(.alwaysTemplate), for: .normal)
        self.clearButton.tintColor = iconColor
        self.textField.textColor = theme.rootController.navigationSearchBar.inputTextColor
        self.textField.tintColor = theme.list.itemAccentColor
        self.textField.keyboardAppearance = theme.rootController.keyboardColor.keyboardAppearance
        self.textField.attributedPlaceholder = NSAttributedString(string: placeholder, font: Font.regular(17.0), textColor: theme.rootController.navigationSearchBar.inputPlaceholderTextColor)

        self.backgroundView.frame = CGRect(origin: CGPoint(), size: size)
        self.backgroundView.update(size: size, cornerRadius: size.height * 0.5, isDark: theme.overallDarkAppearance, tintColor: .init(kind: .panel), isInteractive: true, transition: .immediate)
        self.iconView.frame = CGRect(x: 10.0, y: 0.0, width: 28.0, height: size.height)
        self.clearButton.frame = CGRect(x: size.width - 40.0, y: 0.0, width: 36.0, height: size.height)
        self.textField.frame = CGRect(x: 40.0, y: 0.0, width: size.width - 40.0 - 40.0, height: size.height)
    }
}

final class GiftStoreCatalogScreenComponent: Component {
    typealias EnvironmentType = ViewControllerComponentContainer.Environment

    let context: AccountContext
    let overNavigationContainer: UIView
    let configuration: GiftStoreCatalogConfiguration

    init(context: AccountContext, overNavigationContainer: UIView, configuration: GiftStoreCatalogConfiguration) {
        self.context = context
        self.overNavigationContainer = overNavigationContainer
        self.configuration = configuration
    }

    static func ==(lhs: GiftStoreCatalogScreenComponent, rhs: GiftStoreCatalogScreenComponent) -> Bool {
        if lhs.context !== rhs.context {
            return false
        }
        if lhs.configuration !== rhs.configuration {
            return false
        }
        return true
    }

    private final class ScrollView: UIScrollView {
        override func touchesShouldCancel(in view: UIView) -> Bool {
            return true
        }
    }

    final class View: UIView, UIScrollViewDelegate {
        private let scrollView: ScrollView
        private let edgeEffectView: EdgeEffectView
        private let searchView: GiftStoreCatalogSearchView
        private let loadingView = GiftLoadingShimmerView()
        private let title = ComponentView<Empty>()
        private let subtitle = ComponentView<Empty>()
        private let queryButton = ComponentView<Empty>()
        private let emptyText = ComponentView<Empty>()
        private var items: [AnyHashable: ComponentView<Empty>] = [:]

        private var component: GiftStoreCatalogScreenComponent?
        private(set) weak var state: EmptyComponentState?
        private var environment: EnvironmentType?
        private var isUpdating = false

        private var giftsDisposable: Disposable?
        private var keepUpdatedDisposable: Disposable?
        private var allGifts: [StarGift.Gift]?
        private var query = ""
        private var filtered: [StarGift.Gift] = []
        private var resaleConfiguration: StarsSubscriptionConfiguration?

        private var itemsOrigin: CGFloat = 0.0
        private var itemSize = CGSize()
        private var itemSpacing: CGFloat = 10.0
        private var sideInset: CGFloat = 16.0

        override init(frame: CGRect) {
            self.scrollView = ScrollView()
            self.scrollView.showsVerticalScrollIndicator = true
            self.scrollView.showsHorizontalScrollIndicator = false
            self.scrollView.scrollsToTop = false
            self.scrollView.delaysContentTouches = false
            self.scrollView.canCancelContentTouches = true
            self.scrollView.contentInsetAdjustmentBehavior = .never
            self.scrollView.automaticallyAdjustsScrollIndicatorInsets = false
            self.scrollView.alwaysBounceVertical = true
            self.scrollView.keyboardDismissMode = .onDrag

            self.edgeEffectView = EdgeEffectView()
            self.searchView = GiftStoreCatalogSearchView()

            super.init(frame: frame)

            self.scrollView.delegate = self
            self.addSubview(self.scrollView)
            self.scrollView.addSubview(self.loadingView)
            self.addSubview(self.edgeEffectView)
            self.addSubview(self.searchView)

            self.searchView.textUpdated = { [weak self] text in
                guard let self else {
                    return
                }
                self.query = text
                self.refilter()
                if !self.isUpdating {
                    self.state?.updated(transition: .immediate)
                }
            }
            self.searchView.submitted = { [weak self] in
                self?.submitQuery()
            }
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        deinit {
            self.giftsDisposable?.dispose()
            self.keepUpdatedDisposable?.dispose()
        }

        func scrollToTop() {
            self.scrollView.setContentOffset(CGPoint(), animated: true)
        }

        func scrollViewDidScroll(_ scrollView: UIScrollView) {
            self.updateItems(transition: .immediate)
        }

        private func refilter() {
            guard let allGifts = self.allGifts else {
                self.filtered = []
                return
            }
            let key = giftCatalogSearchKey(giftCatalogNamePart(self.query))
            if key.isEmpty {
                self.filtered = allGifts
            } else {
                let prefixed = allGifts.filter { giftCatalogSearchKey($0.title ?? "").hasPrefix(key) }
                let contained = allGifts.filter { gift in
                    let title = giftCatalogSearchKey(gift.title ?? "")
                    return !title.hasPrefix(key) && title.contains(key)
                }
                self.filtered = prefixed + contained
            }
        }

        private func submitQuery() {
            guard let component = self.component else {
                return
            }
            let query = self.query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty, component.configuration.queryAction(query, self.filtered) != nil else {
                self.searchView.textField.resignFirstResponder()
                return
            }
            self.searchView.textField.resignFirstResponder()
            let controller = self.environment?.controller
            component.configuration.submit(query, self.filtered, {
                return controller?()
            })
        }

        private func openGift(_ gift: StarGift.Gift) {
            guard let component = self.component, let controller = self.environment?.controller() else {
                return
            }
            self.searchView.textField.resignFirstResponder()
            let screen = GiftStoreScreen(context: component.context, peerId: component.context.account.peerId, gift: gift, fakePicker: component.configuration.makePicker(gift))
            controller.push(screen)
        }

        private func updateItems(transition: ComponentTransition) {
            guard let component = self.component, let environment = self.environment, self.itemSize.width > 0.0 else {
                return
            }
            let visibleBounds = self.scrollView.bounds.insetBy(dx: 0.0, dy: -200.0)
            var validIds: [AnyHashable] = []
            for (index, gift) in self.filtered.enumerated() {
                let column = index % 3
                let row = index / 3
                let itemFrame = CGRect(origin: CGPoint(x: self.sideInset + CGFloat(column) * (self.itemSize.width + self.itemSpacing), y: self.itemsOrigin + CGFloat(row) * (self.itemSize.height + self.itemSpacing)), size: self.itemSize)
                if visibleBounds.intersects(itemFrame) {
                    let itemId = AnyHashable(gift.id)
                    validIds.append(itemId)
                    var itemTransition = transition
                    let item: ComponentView<Empty>
                    if let current = self.items[itemId] {
                        item = current
                    } else {
                        item = ComponentView()
                        itemTransition = .immediate
                        self.items[itemId] = item
                    }

                    var ribbon: GiftItemComponent.Ribbon?
                    let subject: GiftItemComponent.Subject
                    if let availability = gift.availability, availability.resale > 0, let minResaleStars = availability.minResaleStars {
                        let priceString = presentationStringsFormattedNumber(Int32(clamping: minResaleStars), environment.dateTimeFormat.groupingSeparator)
                        if let resaleConfiguration = self.resaleConfiguration, minResaleStars == resaleConfiguration.starGiftResaleMaxStarsAmount || availability.resale == 1 {
                            subject = .starGift(gift: gift, price: "# \(priceString)")
                        } else {
                            subject = .starGift(gift: gift, price: "# \(priceString)+")
                        }
                        if gift.soldOut != nil {
                            ribbon = GiftItemComponent.Ribbon(text: environment.strings.Gift_Options_Gift_Resale, color: .green)
                        }
                    } else {
                        subject = .starGift(gift: gift, price: "# \(presentationStringsFormattedNumber(Int32(clamping: gift.price), environment.dateTimeFormat.groupingSeparator))")
                    }

                    let _ = item.update(
                        transition: itemTransition,
                        component: AnyComponent(
                            PlainButtonComponent(
                                content: AnyComponent(
                                    GiftItemComponent(
                                        context: component.context,
                                        style: .glass,
                                        theme: environment.theme,
                                        strings: environment.strings,
                                        peer: nil,
                                        subject: subject,
                                        ribbon: ribbon
                                    )
                                ),
                                effectAlignment: .center,
                                action: { [weak self] in
                                    self?.openGift(gift)
                                },
                                animateAlpha: false
                            )
                        ),
                        environment: {},
                        containerSize: self.itemSize
                    )
                    if let itemView = item.view {
                        if itemView.superview == nil {
                            self.scrollView.addSubview(itemView)
                        }
                        itemTransition.setFrame(view: itemView, frame: itemFrame)
                    }
                }
            }

            var removeIds: [AnyHashable] = []
            for (id, item) in self.items where !validIds.contains(id) {
                removeIds.append(id)
                item.view?.removeFromSuperview()
            }
            for id in removeIds {
                self.items.removeValue(forKey: id)
            }
        }

        func update(component: GiftStoreCatalogScreenComponent, availableSize: CGSize, state: EmptyComponentState, environment: Environment<EnvironmentType>, transition: ComponentTransition) -> CGSize {
            self.isUpdating = true
            defer {
                self.isUpdating = false
            }

            let environment = environment[EnvironmentType.self].value
            let themeUpdated = self.environment?.theme !== environment.theme
            self.environment = environment
            self.state = state

            if self.component == nil {
                self.resaleConfiguration = StarsSubscriptionConfiguration.with(appConfiguration: component.context.currentAppConfiguration.with { $0 })
                self.keepUpdatedDisposable = component.context.engine.payments.keepStarGiftsUpdated().start()
                self.giftsDisposable = (component.context.engine.payments.cachedStarGifts()
                |> deliverOnMainQueue).start(next: { [weak self] gifts in
                    guard let self, let gifts else {
                        return
                    }
                    var seen = Set<Int64>()
                    var listed: [StarGift.Gift] = []
                    var upgradable: [StarGift.Gift] = []
                    for gift in gifts {
                        guard case let .generic(value) = gift, let title = value.title, !title.isEmpty, !seen.contains(value.id) else {
                            continue
                        }
                        if (value.availability?.resale ?? 0) > 0 {
                            seen.insert(value.id)
                            listed.append(value)
                        } else if value.upgradeVariantsCount != nil || value.upgradeStars != nil {
                            seen.insert(value.id)
                            upgradable.append(value)
                        }
                    }
                    self.allGifts = listed + upgradable
                    self.refilter()
                    if !self.isUpdating {
                        self.state?.updated(transition: .immediate)
                    }
                })
            }
            self.component = component

            let theme = environment.theme
            if themeUpdated {
                self.backgroundColor = theme.list.blocksBackgroundColor
            }

            let headerSideInset: CGFloat = 24.0 + environment.safeInsets.left
            var topInset: CGFloat = 0.0
            if environment.statusBarHeight > 0.0 {
                topInset = environment.statusBarHeight - 6.0
            }

            let titleSize = self.title.update(
                transition: transition,
                component: AnyComponent(MultilineTextComponent(
                    text: .plain(NSAttributedString(string: component.configuration.title, font: Font.semibold(17.0), textColor: theme.rootController.navigationBar.primaryTextColor)),
                    horizontalAlignment: .center
                )),
                environment: {},
                containerSize: CGSize(width: availableSize.width - headerSideInset * 2.0 - 120.0, height: 100.0)
            )
            if let titleView = self.title.view {
                if titleView.superview == nil {
                    component.overNavigationContainer.addSubview(titleView)
                }
                transition.setFrame(view: titleView, frame: CGRect(origin: CGPoint(x: floor((availableSize.width - titleSize.width) / 2.0), y: topInset + 22.0), size: titleSize))
            }

            let subtitleSize = self.subtitle.update(
                transition: transition,
                component: AnyComponent(BalancedTextComponent(
                    text: .plain(NSAttributedString(string: component.configuration.subtitle(self.allGifts?.count ?? 0), font: Font.regular(13.0), textColor: theme.rootController.navigationBar.secondaryTextColor)),
                    horizontalAlignment: .center,
                    maximumNumberOfLines: 1
                )),
                environment: {},
                containerSize: CGSize(width: availableSize.width - headerSideInset * 2.0 - 120.0, height: 100.0)
            )
            if let subtitleView = self.subtitle.view {
                if subtitleView.superview == nil {
                    component.overNavigationContainer.addSubview(subtitleView)
                }
                transition.setFrame(view: subtitleView, frame: CGRect(origin: CGPoint(x: floor((availableSize.width - subtitleSize.width) / 2.0), y: topInset + 43.0), size: subtitleSize))
            }

            let searchHeight: CGFloat = 44.0
            let searchFrame = CGRect(x: 16.0 + environment.safeInsets.left, y: environment.navigationHeight + 4.0, width: availableSize.width - 32.0 - environment.safeInsets.left - environment.safeInsets.right, height: searchHeight)
            self.searchView.update(size: searchFrame.size, theme: theme, placeholder: component.configuration.placeholder)
            transition.setFrame(view: self.searchView, frame: searchFrame)

            let topPanelHeight = searchFrame.maxY + 10.0
            let edgeEffectFrame = CGRect(origin: CGPoint(), size: CGSize(width: availableSize.width, height: topPanelHeight + 8.0))
            transition.setFrame(view: self.edgeEffectView, frame: edgeEffectFrame)
            self.edgeEffectView.update(content: theme.list.blocksBackgroundColor, blur: true, rect: edgeEffectFrame, edge: .top, edgeSize: min(30.0, edgeEffectFrame.height), transition: transition)

            var contentHeight = topPanelHeight + 6.0

            let queryTitle = self.query.isEmpty ? nil : component.configuration.queryAction(self.query, self.filtered)
            if let queryTitle {
                let buttonSize = self.queryButton.update(
                    transition: .immediate,
                    component: AnyComponent(PlainButtonComponent(
                        content: AnyComponent(MultilineTextComponent(
                            text: .plain(NSAttributedString(string: queryTitle, font: Font.semibold(17.0), textColor: theme.list.itemAccentColor)),
                            horizontalAlignment: .center,
                            maximumNumberOfLines: 2
                        )),
                        minSize: CGSize(width: availableSize.width - 32.0, height: 44.0),
                        action: { [weak self] in
                            self?.submitQuery()
                        }
                    )),
                    environment: {},
                    containerSize: CGSize(width: availableSize.width - 32.0, height: 100.0)
                )
                if let buttonView = self.queryButton.view {
                    if buttonView.superview == nil {
                        self.scrollView.addSubview(buttonView)
                    }
                    buttonView.isHidden = false
                    buttonView.frame = CGRect(origin: CGPoint(x: floor((availableSize.width - buttonSize.width) / 2.0), y: contentHeight), size: buttonSize)
                }
                contentHeight += buttonSize.height + 8.0
            } else {
                self.queryButton.view?.isHidden = true
            }

            self.sideInset = 16.0 + environment.safeInsets.left
            self.itemSpacing = 10.0
            let optionWidth = floor((availableSize.width - self.sideInset - 16.0 - environment.safeInsets.right - self.itemSpacing * 2.0) / 3.0)
            self.itemSize = CGSize(width: optionWidth, height: 154.0)
            self.itemsOrigin = contentHeight

            if self.allGifts == nil {
                let loadingFrame = CGRect(x: 0.0, y: contentHeight, width: availableSize.width, height: max(0.0, availableSize.height - contentHeight))
                self.loadingView.isHidden = false
                self.loadingView.frame = loadingFrame
                self.loadingView.update(size: loadingFrame.size, theme: theme, itemSize: self.itemSize, transition: .immediate)
                self.emptyText.view?.isHidden = true
                contentHeight = availableSize.height
            } else {
                self.loadingView.isHidden = true
                let rows = (self.filtered.count + 2) / 3
                if rows == 0 {
                    let emptySize = self.emptyText.update(
                        transition: .immediate,
                        component: AnyComponent(BalancedTextComponent(
                            text: .plain(NSAttributedString(string: component.configuration.emptyText, font: Font.regular(15.0), textColor: theme.list.itemSecondaryTextColor)),
                            horizontalAlignment: .center,
                            maximumNumberOfLines: 0
                        )),
                        environment: {},
                        containerSize: CGSize(width: availableSize.width - 64.0, height: 200.0)
                    )
                    if let emptyView = self.emptyText.view {
                        if emptyView.superview == nil {
                            self.scrollView.addSubview(emptyView)
                        }
                        emptyView.isHidden = false
                        emptyView.frame = CGRect(origin: CGPoint(x: floor((availableSize.width - emptySize.width) / 2.0), y: contentHeight + 40.0), size: emptySize)
                    }
                    contentHeight += 40.0 + emptySize.height + 20.0
                } else {
                    self.emptyText.view?.isHidden = true
                    contentHeight += CGFloat(rows) * self.itemSize.height + CGFloat(rows - 1) * self.itemSpacing + 16.0
                }
            }

            let bottomInset = max(environment.safeInsets.bottom, environment.inputHeight) + 16.0
            contentHeight += bottomInset

            if self.scrollView.frame != CGRect(origin: CGPoint(), size: availableSize) {
                self.scrollView.frame = CGRect(origin: CGPoint(), size: availableSize)
            }
            let contentSize = CGSize(width: availableSize.width, height: contentHeight)
            if self.scrollView.contentSize != contentSize {
                self.scrollView.contentSize = contentSize
            }
            let scrollInsets = UIEdgeInsets(top: topPanelHeight, left: 0.0, bottom: environment.inputHeight, right: 0.0)
            if self.scrollView.verticalScrollIndicatorInsets != scrollInsets {
                self.scrollView.verticalScrollIndicatorInsets = scrollInsets
            }

            self.updateItems(transition: transition)

            return availableSize
        }
    }

    func makeView() -> View {
        return View()
    }

    func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<EnvironmentType>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, state: state, environment: environment, transition: transition)
    }
}

public final class GiftStoreCatalogScreen: ViewControllerComponentContainer {
    private let overNavigationContainer: UIView
    private let configuration: GiftStoreCatalogConfiguration

    public init(context: AccountContext, configuration: GiftStoreCatalogConfiguration) {
        self.overNavigationContainer = SparseContainerView()
        self.configuration = configuration

        super.init(context: context, component: GiftStoreCatalogScreenComponent(
            context: context,
            overNavigationContainer: self.overNavigationContainer,
            configuration: configuration
        ), navigationBarAppearance: .transparent, theme: .default, updatedPresentationData: nil)

        self.navigationItem.backBarButtonItem = UIBarButtonItem(title: context.sharedContext.currentPresentationData.with { $0 }.strings.Common_Back, style: .plain, target: nil, action: nil)
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: configuration.manageTitle, style: .plain, target: self, action: #selector(self.managePressed))

        self.scrollToTop = { [weak self] in
            guard let self, let componentView = self.node.hostView.componentView as? GiftStoreCatalogScreenComponent.View else {
                return
            }
            componentView.scrollToTop()
        }

        if let navigationBar = self.navigationBar {
            navigationBar.customOverBackgroundContentView.insertSubview(self.overNavigationContainer, at: 0)
        }
    }

    required public init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    @objc private func managePressed() {
        self.configuration.manage({ [weak self] in
            return self
        })
    }
}
