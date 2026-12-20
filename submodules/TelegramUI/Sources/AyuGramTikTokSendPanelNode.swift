import Foundation
import UIKit
import AsyncDisplayKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramUIPreferences
import AccountContext
import ChatPresentationInterfaceState
import ChatControllerInteraction
import ChatInputContextPanelNode
import ComponentFlow
import GlassBackgroundComponent
import RadialStatusNode
import SGStrings

private let ayuTikTokRowHeight: CGFloat = 64.0

final class AyuGramTikTokSendPanelNode: ChatInputContextPanelNode {
    private(set) var link: String

    private let clipView: UIView
    private let backgroundView: GlassBackgroundView
    private var backgroundIsDark = false
    private let rowNode: HighlightTrackingButtonNode
    private let highlightNode: ASDisplayNode
    private let iconNode: ASImageNode
    private let statusNode: RadialStatusNode
    private let titleNode: ImmediateTextNode
    private let textNode: ImmediateTextNode
    private let closeButton: HighlightableButtonNode

    private let stateDisposable = MetaDisposable()
    private var downloadState: AyuTikTokSendCenter.State = .idle
    private var validLayout: (CGSize, CGFloat, CGFloat, CGFloat)?
    private var currentInterfaceState: ChatPresentationInterfaceState?
    private var hasAppeared = false

    init(context: AccountContext, theme: PresentationTheme, strings: PresentationStrings, fontSize: PresentationFontSize, chatPresentationContext: ChatPresentationContext, link: String) {
        self.link = link

        self.clipView = UIView()
        self.clipView.clipsToBounds = true
        self.clipView.isUserInteractionEnabled = false
        self.backgroundView = GlassBackgroundView()

        self.rowNode = HighlightTrackingButtonNode()
        self.highlightNode = ASDisplayNode()
        self.highlightNode.alpha = 0.0
        self.highlightNode.isUserInteractionEnabled = false
        self.highlightNode.cornerRadius = 14.0

        self.iconNode = ASImageNode()
        self.iconNode.displaysAsynchronously = false
        self.iconNode.isUserInteractionEnabled = false
        self.statusNode = RadialStatusNode(backgroundNodeColor: .clear)
        self.statusNode.isUserInteractionEnabled = false

        self.titleNode = ImmediateTextNode()
        self.titleNode.maximumNumberOfLines = 1
        self.titleNode.isUserInteractionEnabled = false
        self.textNode = ImmediateTextNode()
        self.textNode.maximumNumberOfLines = 1
        self.textNode.isUserInteractionEnabled = false

        self.closeButton = HighlightableButtonNode()
        self.closeButton.hitTestSlop = UIEdgeInsets(top: -10.0, left: -10.0, bottom: -10.0, right: -10.0)

        super.init(context: context, theme: theme, strings: strings, fontSize: fontSize, chatPresentationContext: chatPresentationContext)

        self.isOpaque = false
        self.clipsToBounds = true

        self.view.addSubview(self.clipView)
        self.clipView.addSubview(self.backgroundView)
        self.addSubnode(self.rowNode)
        self.rowNode.addSubnode(self.highlightNode)
        self.rowNode.addSubnode(self.iconNode)
        self.rowNode.addSubnode(self.statusNode)
        self.rowNode.addSubnode(self.titleNode)
        self.rowNode.addSubnode(self.textNode)
        self.addSubnode(self.closeButton)

        self.rowNode.highligthedChanged = { [weak self] highlighted in
            guard let self else {
                return
            }
            if highlighted && self.downloadState == .idle {
                self.highlightNode.layer.removeAnimation(forKey: "opacity")
                self.highlightNode.alpha = 1.0
            } else {
                self.highlightNode.alpha = 0.0
                self.highlightNode.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.25)
            }
        }
        self.rowNode.addTarget(self, action: #selector(self.rowPressed), forControlEvents: .touchUpInside)
        self.closeButton.addTarget(self, action: #selector(self.closePressed), forControlEvents: .touchUpInside)

        self.subscribe()
    }

    deinit {
        self.stateDisposable.dispose()
    }

    func updateLink(_ link: String) {
        if self.link == link {
            return
        }
        self.link = link
        self.subscribe()
    }

    private func subscribe() {
        self.stateDisposable.set((AyuTikTokSendCenter.shared.state(link: self.link)
        |> deliverOnMainQueue).startStrict(next: { [weak self] state in
            guard let self else {
                return
            }
            self.downloadState = state
            self.updateContent(animated: true)
        }))
    }

    @objc private func rowPressed() {
        guard self.downloadState == .idle, let controller = self.interfaceInteraction?.chatController() as? ChatControllerImpl else {
            return
        }
        controller.ayuSendTikTokLink(self.link)
    }

    @objc private func closePressed() {
        if case .downloading = self.downloadState {
            AyuTikTokSendCenter.shared.cancel(link: self.link)
            return
        }
        AyuTikTokSendCenter.shared.dismiss(link: self.link)
        self.interfaceInteraction?.requestLayout(.animated(duration: 0.3, curve: .spring))
    }

    private func updateContent(animated: Bool) {
        guard let interfaceState = self.currentInterfaceState else {
            return
        }
        let theme = interfaceState.theme
        let locale = interfaceState.strings.baseLanguageCode

        self.titleNode.attributedText = NSAttributedString(string: i18n("Ayu.TikTok.SendTitle", locale), font: Font.medium(16.0), textColor: theme.list.itemPrimaryTextColor)
        let subtitle: String
        switch self.downloadState {
        case .idle:
            subtitle = locale.hasPrefix("ru") ? "Загрузить через TikWM и отправить" : "Download via TikWM and send"
            self.statusNode.transitionToState(.none, animated: animated)
            self.iconNode.alpha = 1.0
        case let .downloading(progress):
            if progress > 0.0 {
                subtitle = i18n("Ayu.TikTok.Downloading", locale, "\(Int(progress * 100.0))%")
            } else {
                subtitle = i18n("Ayu.TikTok.Preparing", locale)
            }
            self.statusNode.transitionToState(.progress(color: theme.list.itemAccentColor, lineWidth: 2.0, value: CGFloat(max(progress, 0.05)), cancelEnabled: false, animateRotation: true), animated: animated)
            self.iconNode.alpha = 0.0
        }
        self.textNode.attributedText = NSAttributedString(string: subtitle, font: Font.regular(14.0), textColor: theme.list.itemSecondaryTextColor)

        if self.iconNode.image == nil || self.theme !== theme {
            self.theme = theme
            self.iconNode.image = ayuTikTokIconImage(theme: theme)
            self.closeButton.setImage(ayuTikTokCloseImage(color: theme.list.itemSecondaryTextColor), for: [])
            self.highlightNode.backgroundColor = theme.list.itemHighlightedBackgroundColor
        }

        if let (size, leftInset, rightInset, bottomInset) = self.validLayout {
            self.layoutRow(size: size, leftInset: leftInset, rightInset: rightInset, bottomInset: bottomInset, transition: .immediate)
        }
    }

    private func layoutRow(size: CGSize, leftInset: CGFloat, rightInset: CGFloat, bottomInset: CGFloat, transition: ContainedViewLayoutTransition) {
        let rowFrame = CGRect(x: 0.0, y: max(0.0, size.height - bottomInset - ayuTikTokRowHeight), width: size.width, height: ayuTikTokRowHeight)
        transition.updateFrame(node: self.rowNode, frame: rowFrame)
        self.highlightNode.frame = CGRect(x: leftInset + 6.0, y: 4.0, width: rowFrame.width - leftInset - rightInset - 12.0, height: rowFrame.height - 8.0)

        let iconSize = CGSize(width: 42.0, height: 42.0)
        let iconFrame = CGRect(x: leftInset + 14.0, y: floor((rowFrame.height - iconSize.height) / 2.0), width: iconSize.width, height: iconSize.height)
        self.iconNode.frame = iconFrame
        self.statusNode.frame = iconFrame.insetBy(dx: 5.0, dy: 5.0)

        let closeSize = CGSize(width: 24.0, height: 24.0)
        let closeFrame = CGRect(x: size.width - rightInset - 14.0 - closeSize.width, y: rowFrame.minY + floor((rowFrame.height - closeSize.height) / 2.0), width: closeSize.width, height: closeSize.height)
        transition.updateFrame(node: self.closeButton, frame: closeFrame)

        let textLeft = iconFrame.maxX + 12.0
        let textWidth = max(1.0, closeFrame.minX - 10.0 - textLeft)
        let titleSize = self.titleNode.updateLayout(CGSize(width: textWidth, height: 100.0))
        let textSize = self.textNode.updateLayout(CGSize(width: textWidth, height: 100.0))
        let spacing: CGFloat = 2.0
        let textTop = floor((rowFrame.height - titleSize.height - spacing - textSize.height) / 2.0)
        self.titleNode.frame = CGRect(origin: CGPoint(x: textLeft, y: textTop), size: titleSize)
        self.textNode.frame = CGRect(origin: CGPoint(x: textLeft, y: textTop + titleSize.height + spacing), size: textSize)
    }

    override func updateLayout(size: CGSize, leftInset: CGFloat, rightInset: CGFloat, bottomInset: CGFloat, transition: ContainedViewLayoutTransition, interfaceState: ChatPresentationInterfaceState) {
        let firstLayout = self.validLayout == nil
        self.validLayout = (size, leftInset, rightInset, bottomInset)
        let themeChanged = self.currentInterfaceState?.theme !== interfaceState.theme
        self.currentInterfaceState = interfaceState
        if firstLayout || themeChanged {
            self.updateContent(animated: false)
        }

        transition.updateFrame(view: self.clipView, frame: CGRect(origin: .zero, size: size))
        let backgroundTop = max(0.0, size.height - bottomInset - ayuTikTokRowHeight)
        let backgroundFrame = CGRect(x: 0.0, y: backgroundTop, width: size.width, height: size.height - backgroundTop + 40.0)
        let isDark = interfaceState.theme.overallDarkAppearance
        if self.backgroundView.bounds.size != backgroundFrame.size || self.backgroundIsDark != isDark {
            self.backgroundIsDark = isDark
            self.backgroundView.update(size: backgroundFrame.size, cornerRadius: 20.0, isDark: isDark, tintColor: .init(kind: .panel), transition: ComponentTransition(transition))
        }
        transition.updateFrame(view: self.backgroundView, frame: backgroundFrame)

        self.layoutRow(size: size, leftInset: leftInset, rightInset: rightInset, bottomInset: bottomInset, transition: transition)

        if firstLayout && !self.hasAppeared {
            self.hasAppeared = true
            self.animateIn(offset: size.height - backgroundTop)
        }
    }

    private func animateIn(offset: CGFloat) {
        let from = CGPoint(x: 0.0, y: offset)
        self.backgroundView.layer.animatePosition(from: from, to: CGPoint(), duration: 0.3, timingFunction: kCAMediaTimingFunctionSpring, additive: true)
        self.rowNode.layer.animatePosition(from: from, to: CGPoint(), duration: 0.3, timingFunction: kCAMediaTimingFunctionSpring, additive: true)
        self.closeButton.layer.animatePosition(from: from, to: CGPoint(), duration: 0.3, timingFunction: kCAMediaTimingFunctionSpring, additive: true)
    }

    override func animateOut(completion: @escaping () -> Void) {
        let offset = self.bounds.height - self.rowNode.frame.minY
        let to = CGPoint(x: 0.0, y: offset)
        self.backgroundView.layer.animatePosition(from: CGPoint(), to: to, duration: 0.3, timingFunction: kCAMediaTimingFunctionSpring, removeOnCompletion: false, additive: true, completion: { _ in
            completion()
        })
        self.rowNode.layer.animatePosition(from: CGPoint(), to: to, duration: 0.3, timingFunction: kCAMediaTimingFunctionSpring, removeOnCompletion: false, additive: true)
        self.closeButton.layer.animatePosition(from: CGPoint(), to: to, duration: 0.3, timingFunction: kCAMediaTimingFunctionSpring, removeOnCompletion: false, additive: true)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if self.closeButton.frame.insetBy(dx: -10.0, dy: -10.0).contains(point) {
            return self.closeButton.view
        }
        if self.rowNode.frame.contains(point) {
            return self.rowNode.view
        }
        return nil
    }
}

private func ayuTikTokIconImage(theme: PresentationTheme) -> UIImage? {
    return generateImage(CGSize(width: 42.0, height: 42.0), rotatedContext: { size, context in
        context.clear(CGRect(origin: .zero, size: size))
        let rect = CGRect(origin: .zero, size: size)
        context.addPath(UIBezierPath(roundedRect: rect, cornerRadius: 11.0).cgPath)
        context.setFillColor(theme.list.itemAccentColor.cgColor)
        context.fillPath()
        let triangle = UIBezierPath()
        triangle.move(to: CGPoint(x: 16.5, y: 13.0))
        triangle.addLine(to: CGPoint(x: 29.0, y: 21.0))
        triangle.addLine(to: CGPoint(x: 16.5, y: 29.0))
        triangle.close()
        context.addPath(triangle.cgPath)
        context.setFillColor(UIColor.white.cgColor)
        context.fillPath()
    })
}

private func ayuTikTokCloseImage(color: UIColor) -> UIImage? {
    return generateImage(CGSize(width: 24.0, height: 24.0), rotatedContext: { size, context in
        context.clear(CGRect(origin: .zero, size: size))
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(2.0)
        context.setLineCap(.round)
        context.move(to: CGPoint(x: 7.0, y: 7.0))
        context.addLine(to: CGPoint(x: 17.0, y: 17.0))
        context.move(to: CGPoint(x: 17.0, y: 7.0))
        context.addLine(to: CGPoint(x: 7.0, y: 17.0))
        context.strokePath()
    })
}

func ayuTikTokSendPanel(_ chatPresentationInterfaceState: ChatPresentationInterfaceState, context: AccountContext, currentPanel: ChatInputContextPanelNode?, interfaceInteraction: ChatPanelInterfaceInteraction?, chatPresentationContext: ChatPresentationContext) -> ChatInputContextPanelNode? {
    if chatPresentationInterfaceState.interfaceState.editMessage != nil {
        return nil
    }
    for result in chatPresentationInterfaceState.inputQueryResults.values {
        if case .contextRequestResult = result {
            return nil
        }
    }
    if let channel = chatPresentationInterfaceState.renderedPeer?.peer as? TelegramChannel {
        if channel.hasBannedPermission(.banSendVideos, ignoreDefault: canBypassRestrictions(chatPresentationInterfaceState: chatPresentationInterfaceState)) != nil {
            return nil
        }
    } else if let group = chatPresentationInterfaceState.renderedPeer?.peer as? TelegramGroup {
        if group.hasBannedPermission(.banSendVideos) {
            return nil
        }
    }
    let text = chatPresentationInterfaceState.interfaceState.composeInputState.inputText.string
    guard text.count < 4096, let link = ayuTikTokLink(in: text) else {
        return nil
    }
    if AyuTikTokSendCenter.shared.dismissedLinks.contains(link) && !AyuTikTokSendCenter.shared.isDownloading(link: link) {
        return nil
    }
    if let currentPanel = currentPanel as? AyuGramTikTokSendPanelNode {
        currentPanel.updateLink(link)
        return currentPanel
    }
    let panel = AyuGramTikTokSendPanelNode(context: context, theme: chatPresentationInterfaceState.theme, strings: chatPresentationInterfaceState.strings, fontSize: chatPresentationInterfaceState.fontSize, chatPresentationContext: chatPresentationContext, link: link)
    panel.interfaceInteraction = interfaceInteraction
    return panel
}
