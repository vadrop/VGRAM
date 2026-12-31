import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramPresentationData
import WallpaperBackgroundNode

public enum ChatMessageBackgroundMergeType: Equatable {
    case None, Side, Top(side: Bool), Bottom, Both, Extracted
    
    public init(top: Bool, bottom: Bool, side: Bool) {
        if top && bottom {
            self = .Both
        } else if top {
            self = .Top(side: side)
        } else if bottom {
            if side {
                self = .Side
            } else {
                self = .Bottom
            }
        } else {
            if side {
                self = .Side
            } else {
                self = .None
            }
        }
    }
}

public enum ChatMessageBackgroundType: Equatable {
    case none
    case incoming(ChatMessageBackgroundMergeType)
    case outgoing(ChatMessageBackgroundMergeType)

    public static func ==(lhs: ChatMessageBackgroundType, rhs: ChatMessageBackgroundType) -> Bool {
        switch lhs {
            case .none:
                if case .none = rhs {
                    return true
                } else {
                    return false
                }
            case let .incoming(mergeType):
                if case .incoming(mergeType) = rhs {
                    return true
                } else {
                    return false
                }
            case let .outgoing(mergeType):
                if case .outgoing(mergeType) = rhs {
                    return true
                } else {
                    return false
                }
        }
    }
}

public class ChatMessageBackground: ASDisplayNode {
    public weak var backdropNode: ChatMessageBubbleBackdrop?
        
    public private(set) var type: ChatMessageBackgroundType?
    private var currentHighlighted: Bool?
    private var hasWallpaper: Bool?
    private var graphics: PrincipalThemeEssentialGraphics?
    private let outlineImageNode: ASImageNode
    private weak var backgroundNode: WallpaperBackgroundNode?
    
    private var imageFrame: CGRect?
    private var imageView: UIImageView?
    private var imageViewImage: UIImage?

    private var tearBands: [BubbleTearBand] = []
    private var tearMaskView: BubbleTearMaskView?
    
    // Liquid Glass bubble (Glassgram port, iOS 26+): a clear glass view cut to the bubble shape
    // and a gradient rim. Nothing below is created, computed or laid out while `glassStyle` is nil.
    private var glassStyle: ChatMessageGlassBubbleStyle?
    private var glassTint: UIColor?
    private var glassIsDark: Bool = false
    private var glassView: UIVisualEffectView?
    private var glassMaskView: UIImageView?
    private var rimView: GlassRimView?
    private var appliedGlassTint: UIColor?
    private weak var glassShapeImage: UIImage?

    // MARK: VGram — bubble gradient and glow, in a colour picked in Appearance. Nothing exists while both are off.
    private var vgAccentColor: UIColor?
    private var vgAccentGradient: Bool = false
    private var vgAccentGlow: Bool = false
    private var vgAccentOutlineOnly: Bool = false
    private var vgGradientView: UIView?
    private var vgGradientLayer: CAGradientLayer?
    private var vgGradientMaskView: UIImageView?
    private var vgGlowView: UIImageView?
    private weak var vgAccentShapeImage: UIImage?
    private var quartzDark: Bool?
    private var quartzView: UIView?
    private var quartzMaskView: UIImageView?
    private var quartzFinish: VGQuartz?
    public func vgSetQuartz(dark:Bool) {
        self.quartzDark = dark
        self.layoutQuartz()
    }
    public func vgQuartzLight(_ position:CGFloat) {
        quartzFinish?.move(position)
    }
    private func layoutQuartz() {
        guard isNodeLoaded, let dark = quartzDark, let frame = imageFrame else { return }
        guard let type = self.type, let graphics = self.graphics,
              let shape = bubbleMaskForType(type, graphics:graphics) else {
            quartzView?.isHidden = true
            return
        }
        let host: UIView
        let material: VGQuartz
        if let current = quartzView, let finish = quartzFinish {
            host = current
            material = finish
        } else {
            host = UIView()
            host.isUserInteractionEnabled = false
            host.layer.zPosition = 0.8
            material = VGQuartz()
            quartzView = host
            quartzFinish = material
            self.view.addSubview(host)
        }
        host.isHidden = false
        // The bevel is only a decorative layer. Use exactly the current
        // grouped/tail-aware silhouette, never the enclosing message rectangle.
        host.frame = frame
        let quartzMask: UIImageView
        if let current = self.quartzMaskView {
            quartzMask = current
        } else {
            quartzMask = UIImageView()
            self.quartzMaskView = quartzMask
            host.mask = quartzMask
        }
        if quartzMask.image !== shape {
            quartzMask.image = shape
        }
        quartzMask.frame = host.bounds
        let outgoing: Bool
        let tail: Bool
        switch type {
        case let .incoming(merge), let .outgoing(merge):
            if case .outgoing = type { outgoing = true } else { outgoing = false }
            switch merge {
            case .None, .Bottom: tail = true
            default: tail = false
            }
        case .none:
            host.isHidden = true
            return
        }
        let inset: CGFloat = tail ? 6 : 0
        let body = CGSize(width: max(0, frame.width - inset - 2), height: max(0, frame.height - 2))
        material.attach(host.layer, size: body, radius: min(17, body.height * 0.5), dark: dark,
                        weight: 1.09, surface: outgoing ? .outgoing : .incoming)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        material.layer.frame.origin = CGPoint(x: outgoing ? 1 : 1 + inset, y: 1)
        CATransaction.commit()
    }
    
    public var customHighlightColor: UIColor? {
        didSet {
            self.imageView?.tintColor = self.customHighlightColor
        }
    }
    
    public var backgroundFrame: CGRect = .zero
    
    public var hasImage: Bool {
        self.imageViewImage != nil
    }
    
    public override init() {
        self.outlineImageNode = ASImageNode()
        self.outlineImageNode.displaysAsynchronously = false
        self.outlineImageNode.displayWithoutProcessing = true
        
        super.init()
                
        self.isUserInteractionEnabled = false
        self.addSubnode(self.outlineImageNode)
    }
    
    override public func didLoad() {
        super.didLoad()
        
        let imageView = UIImageView()
        self.imageView = imageView
        self.view.addSubview(imageView)
        
        imageView.image = self.imageViewImage
        imageView.tintColor = self.customHighlightColor
        
        if let imageFrame = self.imageFrame {
            imageView.frame = imageFrame
        }

        if self.glassStyle != nil {
            self.updateGlass()
        }
        self.layoutQuartz()
        if self.vgAccentColor != nil {
            self.vgUpdateAccent()
        }
    }
    
    public func updateLayout(size: CGSize, transition: ContainedViewLayoutTransition) {
        let imageFrame = CGRect(origin: CGPoint(), size: size).insetBy(dx: -1.0, dy: -1.0)
        self.imageFrame = imageFrame
        self.layoutQuartz()
        if let imageView = self.imageView {
            transition.updateFrame(view: imageView, frame: imageFrame)
        }
        transition.updateFrame(node: self.outlineImageNode, frame: CGRect(origin: CGPoint(), size: size).insetBy(dx: -1.0, dy: -1.0))
        self.updateTearMask(size: size, animation: .None)
        if self.glassView != nil {
            self.layoutGlass()
        }
        if self.vgGradientView != nil || self.vgGlowView != nil {
            self.vgLayoutAccent()
        }
    }

    public func updateLayout(size: CGSize, transition: ListViewItemUpdateAnimation) {
        let imageFrame = CGRect(origin: CGPoint(), size: size).insetBy(dx: -1.0, dy: -1.0)
        self.imageFrame = imageFrame
        self.layoutQuartz()
        if let imageView = self.imageView {
            transition.animator.updateFrame(layer: imageView.layer, frame: imageFrame, completion: nil)
        }

        transition.animator.updateFrame(layer: self.outlineImageNode.layer, frame: CGRect(origin: CGPoint(), size: size).insetBy(dx: -1.0, dy: -1.0), completion: nil)
        self.updateTearMask(size: size, animation: transition)
        if self.glassView != nil {
            self.layoutGlass()
        }
        if self.vgGradientView != nil || self.vgGlowView != nil {
            self.vgLayoutAccent()
        }
    }

    /// Draws the bubble as Liquid Glass tinted with `tint` (the theme's bubble colour). `isDark` must
    /// follow the chat theme: themes do not use the system appearance, so without it the glass renders
    /// light (milky) over a dark wallpaper. A nil `style` or `tint`, or a system below iOS 26, shows the
    /// stock bubble. Returns whether the glass is active.
    @discardableResult
    public func setGlass(tint: UIColor?, isDark: Bool, style: ChatMessageGlassBubbleStyle?) -> Bool {
        let effectiveStyle: ChatMessageGlassBubbleStyle? = (ChatMessageGlassBubbleStyle.isAvailable && tint != nil) ? style : nil
        if effectiveStyle == nil && self.glassStyle == nil {
            // The switch is off: nothing to tear down and nothing to compute.
            return false
        }
        self.glassStyle = effectiveStyle
        self.glassTint = effectiveStyle == nil ? nil : tint
        self.glassIsDark = isDark
        self.updateGlass()
        return self.glassView != nil
    }

    private func updateGlass() {
        guard self.isNodeLoaded else {
            return
        }
        var shapeImage: UIImage?
        if let type = self.type, let graphics = self.graphics {
            shapeImage = bubbleMaskForType(type, graphics: graphics)
        }
        if #available(iOS 26.0, *), let style = self.glassStyle, let tint = self.glassTint, let shapeImage {
            let glassMaskView: UIImageView
            if let current = self.glassMaskView {
                glassMaskView = current
            } else {
                glassMaskView = UIImageView()
                self.glassMaskView = glassMaskView
            }
            let glassView: UIVisualEffectView
            if let current = self.glassView {
                glassView = current
            } else {
                glassView = UIVisualEffectView(effect: nil)
                glassView.isUserInteractionEnabled = false
                glassView.mask = glassMaskView
                self.view.insertSubview(glassView, at: 0)
                self.glassView = glassView
                self.appliedGlassTint = nil
            }
            let interfaceStyle: UIUserInterfaceStyle = self.glassIsDark ? .dark : .light
            if glassView.overrideUserInterfaceStyle != interfaceStyle {
                glassView.overrideUserInterfaceStyle = interfaceStyle
                self.appliedGlassTint = nil
            }
            let tintColor = tint.withAlphaComponent(style.tintAlpha)
            if self.appliedGlassTint != tintColor {
                let effect = UIBlurEffect(style: .systemMaterial)
                glassView.effect = effect
                glassView.backgroundColor = tintColor
                self.appliedGlassTint = tintColor
            }
            if self.glassShapeImage !== shapeImage {
                self.glassShapeImage = shapeImage
                glassMaskView.image = shapeImage
                self.rimView?.outlineView.image = style.hasRim ? makeGlassRimImage(fromShape: shapeImage) : nil
            }

            if style.hasRim {
                let rimView: GlassRimView
                if let current = self.rimView {
                    rimView = current
                } else {
                    rimView = GlassRimView(frame: CGRect())
                    rimView.outlineView.image = makeGlassRimImage(fromShape: shapeImage)
                    self.view.insertSubview(rimView, aboveSubview: glassView)
                    self.rimView = rimView
                }
                rimView.apply(style)
            } else if let rimView = self.rimView {
                rimView.removeFromSuperview()
                self.rimView = nil
            }
        } else {
            self.removeGlass()
        }

        let isGlass = self.glassView != nil
        // The solid image stays for the highlighted state so a selected or tapped bubble still reads.
        self.imageView?.isHidden = isGlass && self.currentHighlighted != true
        self.outlineImageNode.isHidden = isGlass
        if isGlass {
            self.layoutGlass()
        }
    }

    /// MARK: VGram — a soft gradient over the bubble and/or a glow around its edge in `color`. Pass nil to remove.
    public func vgSetAccent(color: UIColor?, gradient: Bool, glow: Bool, outline: Bool = false) {
        let color = (gradient || glow || outline) ? color : nil
        if color == nil && self.vgAccentColor == nil {
            return
        }
        self.vgAccentColor = color
        self.vgAccentGradient = color != nil && gradient
        self.vgAccentGlow = color != nil && (glow || outline)
        self.vgAccentOutlineOnly = outline && !glow
        self.vgUpdateAccent()
    }

    private func vgUpdateAccent() {
        guard self.isNodeLoaded else {
            return
        }
        var shapeImage: UIImage?
        if let type = self.type, let graphics = self.graphics {
            shapeImage = bubbleMaskForType(type, graphics: graphics)
        }
        guard let color = self.vgAccentColor, let shapeImage else {
            self.vgGradientView?.removeFromSuperview()
            self.vgGradientView = nil
            self.vgGradientLayer = nil
            self.vgGradientMaskView = nil
            self.vgGlowView?.removeFromSuperview()
            self.vgGlowView = nil
            self.vgAccentShapeImage = nil
            return
        }
        let shapeChanged = self.vgAccentShapeImage !== shapeImage
        self.vgAccentShapeImage = shapeImage

        if self.vgAccentGradient {
            let gradientView: UIView
            let gradientLayer: CAGradientLayer
            let maskView: UIImageView
            if let current = self.vgGradientView, let currentLayer = self.vgGradientLayer, let currentMask = self.vgGradientMaskView {
                gradientView = current
                gradientLayer = currentLayer
                maskView = currentMask
            } else {
                gradientView = UIView()
                gradientView.isUserInteractionEnabled = false
                gradientLayer = CAGradientLayer()
                gradientLayer.startPoint = CGPoint(x: 0.0, y: 0.0)
                gradientLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
                gradientView.layer.addSublayer(gradientLayer)
                maskView = UIImageView()
                gradientView.mask = maskView
                if let imageView = self.imageView {
                    self.view.insertSubview(gradientView, aboveSubview: imageView)
                } else {
                    self.view.addSubview(gradientView)
                }
                self.vgGradientView = gradientView
                self.vgGradientLayer = gradientLayer
                self.vgGradientMaskView = maskView
            }
            gradientLayer.colors = [color.withAlphaComponent(0.45).cgColor, color.withAlphaComponent(0.12).cgColor, UIColor.clear.cgColor]
            gradientLayer.locations = [0.0, 0.55, 1.0]
            if shapeChanged || maskView.image == nil {
                maskView.image = shapeImage
            }
        } else if let gradientView = self.vgGradientView {
            gradientView.removeFromSuperview()
            self.vgGradientView = nil
            self.vgGradientLayer = nil
            self.vgGradientMaskView = nil
        }

        if self.vgAccentGlow {
            let glowView: UIImageView
            if let current = self.vgGlowView {
                glowView = current
            } else {
                glowView = UIImageView()
                glowView.isUserInteractionEnabled = false
                glowView.layer.shadowOffset = CGSize()
                glowView.layer.shadowRadius = 7.0
                glowView.layer.shadowOpacity = 0.85
                self.view.insertSubview(glowView, at: 0)
                self.vgGlowView = glowView
            }
            if shapeChanged || glowView.image == nil {
                glowView.image = makeGlassRimImage(fromShape: shapeImage)
            }
            glowView.tintColor = color
            glowView.layer.shadowColor = color.cgColor
            glowView.layer.shadowOpacity = self.vgAccentOutlineOnly ? 0.0 : 0.85
        } else if let glowView = self.vgGlowView {
            glowView.removeFromSuperview()
            self.vgGlowView = nil
        }
        self.vgLayoutAccent()
    }

    private func vgLayoutAccent() {
        guard let imageFrame = self.imageFrame else {
            return
        }
        if let gradientView = self.vgGradientView {
            gradientView.frame = imageFrame
            self.vgGradientLayer?.frame = gradientView.bounds
            self.vgGradientMaskView?.frame = gradientView.bounds
        }
        if let glowView = self.vgGlowView {
            glowView.frame = imageFrame
        }
    }

    private func removeGlass() {
        if let glassView = self.glassView {
            glassView.removeFromSuperview()
            self.glassView = nil
        }
        if let rimView = self.rimView {
            rimView.removeFromSuperview()
            self.rimView = nil
        }
        self.glassMaskView = nil
        self.glassShapeImage = nil
        self.appliedGlassTint = nil
    }

    private func layoutGlass() {
        guard let imageFrame = self.imageFrame else {
            return
        }
        if let glassView = self.glassView, let glassMaskView = self.glassMaskView {
            // Keep the glass view tall enough to render as clear glass; the shape mask cuts it back.
            let glassHeight = max(imageFrame.height, ChatMessageGlassBubbleStyle.minGlassHeight)
            let glassFrame = CGRect(x: imageFrame.minX, y: floor(imageFrame.midY - glassHeight / 2.0), width: imageFrame.width, height: glassHeight)
            glassView.frame = glassFrame
            glassMaskView.frame = CGRect(x: 0.0, y: imageFrame.minY - glassFrame.minY, width: imageFrame.width, height: imageFrame.height)
        }
        if let rimView = self.rimView {
            rimView.frame = imageFrame
            rimView.outlineView.frame = rimView.bounds
        }
    }

    public func setMaskMode(_ maskMode: Bool) {
        if let type = self.type, let hasWallpaper = self.hasWallpaper, let highlighted = self.currentHighlighted, let graphics = self.graphics {
            self.setType(type: type, highlighted: highlighted, graphics: graphics, maskMode: maskMode, hasWallpaper: hasWallpaper, transition: .immediate, backgroundNode: self.backgroundNode)
        }
    }

    /// Cuts full-width bands out of the bubble. Bands are in this node's own coordinate space and
    /// must already have been through `resolveBubbleTearBands`.
    public func setTearBands(_ bands: [BubbleTearBand], animation: ListViewItemUpdateAnimation) {
        self.tearBands = bands
        self.updateTearMask(size: self.bounds.size, animation: animation)
    }

    /// `size` is passed rather than read from `bounds` because the layout passes above set the
    /// node's own frame afterwards — reading `bounds` here would mask against the previous size.
    private func updateTearMask(size: CGSize, animation: ListViewItemUpdateAnimation) {
        if self.tearBands.isEmpty {
            if let tearMaskView = self.tearMaskView {
                self.tearMaskView = nil
                self.view.mask = nil
                tearMaskView.removeFromSuperview()
            }
            return
        }

        let tearMaskView: BubbleTearMaskView
        if let current = self.tearMaskView {
            tearMaskView = current
        } else if let created = BubbleTearMaskView.make() {
            tearMaskView = created
            self.tearMaskView = created
            self.view.mask = created
        } else {
            // No `luminanceToAlpha` on this build: leave the bubble whole rather than mask it with
            // a surface that cannot punch holes.
            return
        }

        // The image view and the outline node are both inset by -1, and a mask layer clips to its
        // own bounds, so the mask has to cover more than `bounds`.
        let maskFrame = CGRect(origin: CGPoint(), size: size).insetBy(dx: -bubbleTearMaskInset, dy: -bubbleTearMaskInset)
        tearMaskView.frame = maskFrame
        tearMaskView.update(
            bands: self.tearBands.map { $0.offsetBy(dx: -maskFrame.minX, dy: -maskFrame.minY) },
            tailInsets: BubbleTearTailInsets(type: self.type ?? .none),
            animation: animation
        )
    }
    
    public func currentCorners(bubbleCorners: PresentationChatBubbleCorners) -> (topLeftRadius: CGFloat, topRightRadius: CGFloat, bottomLeftRadius: CGFloat, bottomRightRadius: CGFloat, drawTail: Bool)? {
        if !bubbleCorners.bubbleMode {
            // Bubble mode off draws bubbles without a tail (see PrincipalThemeEssentialGraphics).
            guard var corners = self.currentCornersWithTail(bubbleCorners: bubbleCorners) else {
                return nil
            }
            corners.drawTail = false
            return corners
        }
        return self.currentCornersWithTail(bubbleCorners: bubbleCorners)
    }
    
    private func currentCornersWithTail(bubbleCorners: PresentationChatBubbleCorners) -> (topLeftRadius: CGFloat, topRightRadius: CGFloat, bottomLeftRadius: CGFloat, bottomRightRadius: CGFloat, drawTail: Bool)? {
        guard let type = self.type else {
            return nil
        }
        
        let maxRadius = bubbleCorners.mainRadius
        let minRadius = (bubbleCorners.mergeBubbleCorners && maxRadius >= 10.0) ? bubbleCorners.auxiliaryRadius : maxRadius
        let runRadius = bubbleCorners.bubbleMode ? maxRadius : minRadius
        
        switch type {
        case .none:
            return nil
        case let .incoming(mergeType):
            switch mergeType {
            case .None:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: true, neighbors: .none)
            case let .Top(side):
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: side ? minRadius : runRadius, incoming: true, neighbors: .top(side: side))
            case .Bottom:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: runRadius, incoming: true, neighbors: .bottom)
            case .Both:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: runRadius, incoming: true, neighbors: .both)
            case .Side:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: true, neighbors: .side)
            case .Extracted:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: true, neighbors: .extracted)
            }
        case let .outgoing(mergeType):
            switch mergeType {
            case .None:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: false, neighbors: .none)
            case let .Top(side):
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: side ? minRadius : runRadius, incoming: false, neighbors: .top(side: side))
            case .Bottom:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: runRadius, incoming: false, neighbors: .bottom)
            case .Both:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: runRadius, incoming: false, neighbors: .both)
            case .Side:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: false, neighbors: .side)
            case .Extracted:
                return messageBubbleArguments(maxCornerRadius: maxRadius, minCornerRadius: minRadius, incoming: false, neighbors: .extracted)
            }
        }
    }
    
    public func setType(type: ChatMessageBackgroundType, highlighted: Bool, graphics: PrincipalThemeEssentialGraphics, maskMode: Bool, hasWallpaper: Bool, transition: ContainedViewLayoutTransition, backgroundNode: WallpaperBackgroundNode?) {
        let previousType = self.type
        // Always re-evaluate the actual paired backdrop on a layout pass.
        // The account/wallpaper can change before its portal is ready; do not
        // suppress the flat fallback based only on a cached wallpaper answer.
        let drawsBackdrop = self.backdropNode?.hasMaskedContent == true
        self.type = type
        self.currentHighlighted = highlighted
        self.graphics = graphics
        self.backgroundNode = backgroundNode
        self.hasWallpaper = hasWallpaper
        
        var image: UIImage?
        
        switch type {
        case .none:
            image = nil
        case let .incoming(mergeType):
            if drawsBackdrop, !highlighted {
                image = nil
            } else {
                switch mergeType {
                case .None:
                    image = highlighted ? graphics.chatMessageBackgroundIncomingHighlightedImage : graphics.chatMessageBackgroundIncomingImage
                case let .Top(side):
                    if side {
                        image = highlighted ? graphics.chatMessageBackgroundIncomingMergedTopSideHighlightedImage : graphics.chatMessageBackgroundIncomingMergedTopSideImage
                    } else {
                        image = highlighted ? graphics.chatMessageBackgroundIncomingMergedTopHighlightedImage : graphics.chatMessageBackgroundIncomingMergedTopImage
                    }
                case .Bottom:
                    image = highlighted ? graphics.chatMessageBackgroundIncomingMergedBottomHighlightedImage : graphics.chatMessageBackgroundIncomingMergedBottomImage
                case .Both:
                    image = highlighted ? graphics.chatMessageBackgroundIncomingMergedBothHighlightedImage : graphics.chatMessageBackgroundIncomingMergedBothImage
                case .Side:
                    image = highlighted ? graphics.chatMessageBackgroundIncomingMergedSideHighlightedImage : graphics.chatMessageBackgroundIncomingMergedSideImage
                case .Extracted:
                    image = graphics.chatMessageBackgroundIncomingExtractedImage
                }
            }
        case let .outgoing(mergeType):
            if drawsBackdrop, !highlighted {
                image = nil
            } else {
                switch mergeType {
                case .None:
                    image = highlighted ? graphics.chatMessageBackgroundOutgoingHighlightedImage : graphics.chatMessageBackgroundOutgoingImage
                case let .Top(side):
                    if side {
                        image = highlighted ? graphics.chatMessageBackgroundOutgoingMergedTopSideHighlightedImage : graphics.chatMessageBackgroundOutgoingMergedTopSideImage
                    } else {
                        image = highlighted ? graphics.chatMessageBackgroundOutgoingMergedTopHighlightedImage : graphics.chatMessageBackgroundOutgoingMergedTopImage
                    }
                case .Bottom:
                    image = highlighted ? graphics.chatMessageBackgroundOutgoingMergedBottomHighlightedImage : graphics.chatMessageBackgroundOutgoingMergedBottomImage
                case .Both:
                    image = highlighted ? graphics.chatMessageBackgroundOutgoingMergedBothHighlightedImage : graphics.chatMessageBackgroundOutgoingMergedBothImage
                case .Side:
                    image = highlighted ? graphics.chatMessageBackgroundOutgoingMergedSideHighlightedImage : graphics.chatMessageBackgroundOutgoingMergedSideImage
                case .Extracted:
                    image = graphics.chatMessageBackgroundOutgoingExtractedImage
                }
            }
        }
        
        let outlineImage: UIImage?
        if hasWallpaper {
            switch type {
            case .none:
                outlineImage = nil
            case let .incoming(mergeType):
                switch mergeType {
                case .None:
                    outlineImage = graphics.chatMessageBackgroundIncomingOutlineImage
                case let .Top(side):
                    if side {
                        outlineImage = graphics.chatMessageBackgroundIncomingMergedTopSideOutlineImage
                    } else {
                        outlineImage = graphics.chatMessageBackgroundIncomingMergedTopOutlineImage
                    }
                case .Bottom:
                    outlineImage = graphics.chatMessageBackgroundIncomingMergedBottomOutlineImage
                case .Both:
                    outlineImage = graphics.chatMessageBackgroundIncomingMergedBothOutlineImage
                case .Side:
                    outlineImage = graphics.chatMessageBackgroundIncomingMergedSideOutlineImage
                case .Extracted:
                    outlineImage = graphics.chatMessageBackgroundIncomingExtractedOutlineImage
                }
            case let .outgoing(mergeType):
                switch mergeType {
                case .None:
                    outlineImage = graphics.chatMessageBackgroundOutgoingOutlineImage
                case let .Top(side):
                    if side {
                        outlineImage = graphics.chatMessageBackgroundOutgoingMergedTopSideOutlineImage
                    } else {
                        outlineImage = graphics.chatMessageBackgroundOutgoingMergedTopOutlineImage
                    }
                case .Bottom:
                    outlineImage = graphics.chatMessageBackgroundOutgoingMergedBottomOutlineImage
                case .Both:
                    outlineImage = graphics.chatMessageBackgroundOutgoingMergedBothOutlineImage
                case .Side:
                    outlineImage = graphics.chatMessageBackgroundOutgoingMergedSideOutlineImage
                case .Extracted:
                    outlineImage = graphics.chatMessageBackgroundOutgoingExtractedOutlineImage
                }
            }
        } else {
            outlineImage = nil
        }
        
        if let previousType = previousType, previousType != .none, type == .none {
            if transition.isAnimated, let imageView = self.imageView {
                let tempLayer = CALayer()
                tempLayer.contents = imageView.layer.contents
                tempLayer.contentsScale = imageView.layer.contentsScale
                tempLayer.rasterizationScale = imageView.layer.rasterizationScale
                tempLayer.contentsGravity = imageView.layer.contentsGravity
                tempLayer.contentsCenter = imageView.layer.contentsCenter
                
                tempLayer.frame = imageView.frame
                self.layer.insertSublayer(tempLayer, above: imageView.layer)
                transition.updateAlpha(layer: tempLayer, alpha: 0.0, completion: { [weak tempLayer] _ in
                    tempLayer?.removeFromSuperlayer()
                })
            }
        } else if transition.isAnimated, let imageView = self.imageView {
            if let previousContents = imageView.layer.contents {
                if let image = image {
                    if (previousContents as AnyObject) !== image.cgImage {
                        imageView.layer.animate(from: previousContents as AnyObject, to: image.cgImage! as AnyObject, keyPath: "contents", timingFunction: CAMediaTimingFunctionName.easeInEaseOut.rawValue, duration: 0.42)
                    }
                } else {
                    let tempLayer = CALayer()
                    tempLayer.contents = imageView.layer.contents
                    tempLayer.contentsScale = imageView.layer.contentsScale
                    tempLayer.rasterizationScale = imageView.layer.rasterizationScale
                    tempLayer.contentsGravity = imageView.layer.contentsGravity
                    tempLayer.contentsCenter = imageView.layer.contentsCenter
                    tempLayer.compositingFilter = imageView.layer.compositingFilter
                    
                    tempLayer.frame = imageView.frame
                    
                    imageView.superview?.layer.insertSublayer(tempLayer, above: imageView.layer)
                    transition.updateAlpha(layer: tempLayer, alpha: 0.0, completion: { [weak tempLayer] _ in
                        tempLayer?.removeFromSuperlayer()
                    })
                }
            }
        }
        
        self.imageViewImage = image
        if let imageView = self.imageView {
            imageView.image = image
        }
        
        self.outlineImageNode.image = outlineImage
        if self.glassStyle != nil || self.glassView != nil {
            self.updateGlass()
        }
        self.layoutQuartz()
        if self.vgAccentColor != nil {
            self.vgUpdateAccent()
        }
    }

    public func animateFrom(sourceView: UIView, transition: CombinedTransition) {
        if transition.isAnimated {
            self.imageView?.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.1)
            self.outlineImageNode.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.1)
            
            let sourceViewFrame = sourceView.frame

            self.view.addSubview(sourceView)

            sourceView.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.15, removeOnCompletion: false, completion: { [weak sourceView] _ in
                sourceView?.removeFromSuperview()
            })

            if let imageView = self.imageView {
                transition.animateFrame(layer: imageView.layer, from: sourceView.frame)
                transition.updateFrame(layer: sourceView.layer, frame: CGRect(origin: imageView.frame.origin, size: CGSize(width: imageView.frame.width - 7.0, height: imageView.frame.height)))
            }
            transition.animateFrame(layer: self.outlineImageNode.layer, from: sourceViewFrame)
        }
    }
}

public final class ChatMessageShadowNode: ASDisplayNode {
    private let contentNode: ASImageNode
    private var graphics: PrincipalThemeEssentialGraphics?
    
    public override init() {
        self.contentNode = ASImageNode()
        self.contentNode.isLayerBacked = true
        self.contentNode.displaysAsynchronously = false
        self.contentNode.displayWithoutProcessing = true
        
        super.init()
        
        self.transform = CATransform3DMakeRotation(CGFloat.pi, 0.0, 0.0, 1.0)
        
        self.isLayerBacked = true
        
        self.addSubnode(self.contentNode)
    }
    
    public func setType(type: ChatMessageBackgroundType, hasWallpaper: Bool, graphics: PrincipalThemeEssentialGraphics) {
        let shadowImage: UIImage?
        
        if hasWallpaper {
            switch type {
            case .none:
                shadowImage = nil
            case let .incoming(mergeType):
                switch mergeType {
                case .None:
                    shadowImage = graphics.chatMessageBackgroundIncomingShadowImage
                case let .Top(side):
                    if side {
                        shadowImage = graphics.chatMessageBackgroundIncomingMergedTopSideShadowImage
                    } else {
                        shadowImage = graphics.chatMessageBackgroundIncomingMergedTopShadowImage
                    }
                case .Bottom:
                    shadowImage = graphics.chatMessageBackgroundIncomingMergedBottomShadowImage
                case .Both:
                    shadowImage = graphics.chatMessageBackgroundIncomingMergedBothShadowImage
                case .Side:
                    shadowImage = graphics.chatMessageBackgroundIncomingMergedSideShadowImage
                case .Extracted:
                    shadowImage = nil
                }
            case let .outgoing(mergeType):
                switch mergeType {
                case .None:
                    shadowImage = graphics.chatMessageBackgroundOutgoingShadowImage
                case let .Top(side):
                    if side {
                        shadowImage = graphics.chatMessageBackgroundOutgoingMergedTopSideShadowImage
                    } else {
                        shadowImage = graphics.chatMessageBackgroundOutgoingMergedTopShadowImage
                    }
                case .Bottom:
                    shadowImage = graphics.chatMessageBackgroundOutgoingMergedBottomShadowImage
                case .Both:
                    shadowImage = graphics.chatMessageBackgroundOutgoingMergedBothShadowImage
                case .Side:
                    shadowImage = graphics.chatMessageBackgroundOutgoingMergedSideShadowImage
                case .Extracted:
                    shadowImage = nil
                }
            }
        } else {
            shadowImage = nil
        }
        
        self.contentNode.image = shadowImage
    }
    
    public func updateLayout(backgroundFrame: CGRect, animator: ControlledTransitionAnimator) {
        animator.updateFrame(layer: self.contentNode.layer, frame: CGRect(origin: CGPoint(x: backgroundFrame.minX - 10.0, y: backgroundFrame.minY - 10.0), size: CGSize(width: backgroundFrame.width + 20.0, height: backgroundFrame.height + 20.0)), completion: nil)
    }
    
    public func updateLayout(backgroundFrame: CGRect, transition: ContainedViewLayoutTransition) {
        transition.updateFrame(layer: self.contentNode.layer, frame: CGRect(origin: CGPoint(x: backgroundFrame.minX - 10.0, y: backgroundFrame.minY - 10.0), size: CGSize(width: backgroundFrame.width + 20.0, height: backgroundFrame.height + 20.0)), completion: nil)
    }
}


private let maskInset: CGFloat = 1.0

public func bubbleMaskForType(_ type: ChatMessageBackgroundType, graphics: PrincipalThemeEssentialGraphics) -> UIImage? {
    let image: UIImage?
    switch type {
    case .none:
        image = nil
    case let .incoming(mergeType):
        switch mergeType {
        case .None:
            image = graphics.chatMessageBackgroundIncomingMaskImage
        case let .Top(side):
            if side {
                image = graphics.chatMessageBackgroundIncomingMergedTopSideMaskImage
            } else {
                image = graphics.chatMessageBackgroundIncomingMergedTopMaskImage
            }
        case .Bottom:
            image = graphics.chatMessageBackgroundIncomingMergedBottomMaskImage
        case .Both:
            image = graphics.chatMessageBackgroundIncomingMergedBothMaskImage
        case .Side:
            image = graphics.chatMessageBackgroundIncomingMergedSideMaskImage
        case .Extracted:
            image = graphics.chatMessageBackgroundIncomingExtractedMaskImage
        }
    case let .outgoing(mergeType):
        switch mergeType {
        case .None:
            image = graphics.chatMessageBackgroundOutgoingMaskImage
        case let .Top(side):
            if side {
                image = graphics.chatMessageBackgroundOutgoingMergedTopSideMaskImage
            } else {
                image = graphics.chatMessageBackgroundOutgoingMergedTopMaskImage
            }
        case .Bottom:
            image = graphics.chatMessageBackgroundOutgoingMergedBottomMaskImage
        case .Both:
            image = graphics.chatMessageBackgroundOutgoingMergedBothMaskImage
        case .Side:
            image = graphics.chatMessageBackgroundOutgoingMergedSideMaskImage
        case .Extracted:
            image = graphics.chatMessageBackgroundOutgoingExtractedMaskImage
        }
    }
    return image
}

/// A bubble background of one colour, in place of the wallpaper's: `ChatMessageBubbleBackdrop.solidFill`.
private final class SolidBubbleBackgroundNode: ASDisplayNode, WallpaperBubbleBackgroundNode {
    var implicitContentUpdate: Bool = true

    init(color: UIColor) {
        super.init()

        self.isLayerBacked = true
        self.backgroundColor = color
    }

    func reloadBindings() {
    }
}

public final class ChatMessageBubbleBackdrop: ASDisplayNode {
    public private(set) var backgroundContent: WallpaperBubbleBackgroundNode?

    /// One colour the bubble is painted in instead of the wallpaper's bubble background (its gradient, the wallpaper
    /// behind a translucent fill): the content's `ChatMessageBubbleContentProperties.bubbleFill`, sdk-v1 §5.1's rule
    /// for a message widget in a gradient bubble. Applied by the next `setType`; nil, the wallpaper's.
    public var solidFill: UIColor?
    
    private var currentType: ChatMessageBackgroundType?
    private var currentMaskMode: Bool?
    /// The wallpaper's `hasBubbleBackground` answer `backgroundContent` was built for.
    private var contentDrawsBubble: Bool?

    /// Hides the gradient / wallpaper bubble fill while the bubble above it is drawn as Liquid Glass.
    public var hidesContentForGlass: Bool = false {
        didSet {
            if self.hidesContentForGlass != oldValue {
                self.backgroundContent?.isHidden = self.hidesContentForGlass
            }
        }
    }
    /// The `solidFill` `backgroundContent` was built for.
    private var contentSolidFill: UIColor?
    private var theme: ChatPresentationThemeData?
    private var essentialGraphics: PrincipalThemeEssentialGraphics?
    private weak var backgroundNode: WallpaperBackgroundNode?
    
    // Not a bare `UIImageView` any more: when the bubble is torn this view also carries the
    // `luminanceToAlpha` filter and the black bands. See `BubbleBackdropMaskView`.
    //
    // Still public — `ChatMessageInstantVideoBubbleContentNode` sets `overrideMask` and adds its
    // own round `BubbleMaskLayer` as a sublayer here. That keeps working: the extra layer lands
    // above the (now empty) shape image, and an instant-video bubble never carries unsupported
    // content, so it is never torn and never filtered.
    public var maskView: BubbleBackdropMaskView?
    private var fixedMaskMode: Bool?
    private var tearBands: [BubbleTearBand] = []

    
    public var overrideMask: Bool = false {
        didSet {
            self.maskView?.image = nil
        }
    }
    
    public var hasImage: Bool {
        return self.backgroundContent != nil
    }

    // Consumers set the backdrop type before the foreground. Only a real,
    // shaped fill can replace the fallback; a missing portal cannot.
    fileprivate var hasMaskedContent: Bool {
        return self.backgroundContent != nil && self.maskView != nil
    }
    
    public override var frame: CGRect {
        didSet {
            if let maskView = self.maskView {
                let maskFrame = self.bounds.insetBy(dx: -maskInset, dy: -maskInset)
                if maskView.frame != maskFrame {
                    maskView.frame = maskFrame
                }
            }
            if let backgroundContent = self.backgroundContent {
                backgroundContent.frame = self.bounds
            }
        }
    }
    
    public override init() {
        super.init()
        
        self.clipsToBounds = true
    }
    
    public func setMaskMode(_ maskMode: Bool) {
        if let currentType = self.currentType, let theme = self.theme, let essentialGraphics = self.essentialGraphics {
            self.setType(type: currentType, theme: theme, essentialGraphics: essentialGraphics, maskMode: maskMode, backgroundNode: self.backgroundNode)
        }
    }

    /// Cuts full-width bands out of the wallpaper backdrop. Bands are in this node's own
    /// coordinate space and must already have been through `resolveBubbleTearBands`.
    public func setTearBands(_ bands: [BubbleTearBand], animation: ListViewItemUpdateAnimation) {
        self.tearBands = bands
        self.updateTearBands(animation: animation)
    }

    private func updateTearBands(animation: ListViewItemUpdateAnimation) {
        guard let maskView = self.maskView else {
            return
        }
        // The mask sits at `bounds.insetBy(-maskInset, -maskInset)`, so its origin is a constant
        // (-1, -1) offset from the node's own space regardless of size.
        let maskOrigin = maskView.frame.origin
        maskView.update(
            bands: self.tearBands.map { $0.offsetBy(dx: -maskOrigin.x, dy: -maskOrigin.y) },
            tailInsets: BubbleTearTailInsets(type: self.currentType ?? .none),
            animation: animation
        )
    }
        
    public func setType(type: ChatMessageBackgroundType, theme: ChatPresentationThemeData, essentialGraphics: PrincipalThemeEssentialGraphics, maskMode inputMaskMode: Bool, backgroundNode: WallpaperBackgroundNode?) {
        // A color/gradient/portal is rectangular by nature. Its own shape
        // mask is mandatory whenever a bubble exists, regardless of whether
        // the chat uses a flat color, photo, pattern or animated wallpaper.
        // Preserve the caller's mask when it is explicitly requested (e.g.
        // instant-video overrides), including during extraction.
        let maskMode = type != .none || (self.fixedMaskMode ?? inputMaskMode)

        var typeUpdated = false
        if self.currentType != type || self.theme != theme || self.currentMaskMode != maskMode || self.essentialGraphics !== essentialGraphics || self.backgroundNode !== backgroundNode {
            typeUpdated = self.currentType != type || self.theme != theme || self.currentMaskMode != maskMode || self.backgroundNode !== backgroundNode

            self.currentType = type
            self.theme = theme
            self.essentialGraphics = essentialGraphics
            self.backgroundNode = backgroundNode
            
            if maskMode != self.currentMaskMode {
                self.currentMaskMode = maskMode
                
                if maskMode {
                    let maskView: BubbleBackdropMaskView
                    if let current = self.maskView {
                        maskView = current
                    } else {
                        maskView = BubbleBackdropMaskView()
                        maskView.frame = self.bounds.insetBy(dx: -maskInset, dy: -maskInset)
                        self.maskView = maskView
                        self.view.mask = maskView
                    }
                } else {
                    if let _ = self.maskView {
                        self.view.mask = nil
                        self.maskView = nil
                    }
                }
            }

            if let backgroundContent = self.backgroundContent {
                backgroundContent.frame = self.bounds
            }

            if let maskView = self.maskView {
                maskView.image = self.overrideMask ? nil : bubbleMaskForType(type, graphics: essentialGraphics)
            }

            // A mask created or re-imaged just now has no bands yet.
            self.updateTearBands(animation: .None)
        }

        // Outside the block above on purpose: see `updateContent`.
        self.updateContent(type: type, backgroundNode: backgroundNode, typeUpdated: typeUpdated)
    }

    /// Runs on every pass, not only when the type changes. The wallpaper can
    /// start or stop drawing bubbles when it changes or its portal becomes ready.
    /// The foreground evaluates this actual content after we update it, so a
    /// transient miss renders the fallback rather than a bare message.
    ///
    /// Internal for the tests; everything else goes through `setType`.
    func updateContent(type: ChatMessageBackgroundType, backgroundNode: WallpaperBackgroundNode?, typeUpdated: Bool) {
        let drawsBubble: Bool
        switch type {
        case .none:
            drawsBubble = false
        case .incoming:
            drawsBubble = backgroundNode?.hasBubbleBackground(for: .incoming) ?? false
        case .outgoing:
            drawsBubble = backgroundNode?.hasBubbleBackground(for: .outgoing) ?? false
        }
        let solidFill = self.solidFill
        if !typeUpdated && self.contentDrawsBubble == drawsBubble && self.contentSolidFill == solidFill && (!drawsBubble || self.backgroundContent != nil) {
            return
        }
        self.contentDrawsBubble = drawsBubble
        self.contentSolidFill = solidFill

        if let backgroundContent = self.backgroundContent {
            self.backgroundContent = nil
            backgroundContent.removeFromSupernode()
        }

        if let solidFill, type != .none {
            // The same silhouette used by all other fills shapes this color;
            // the foreground yields to this real, masked backdrop.
            let backgroundContent = SolidBubbleBackgroundNode(color: solidFill)
            backgroundContent.frame = self.bounds
            backgroundContent.isHidden = self.hidesContentForGlass
            self.backgroundContent = backgroundContent
            self.insertSubnode(backgroundContent, at: 0)
            return
        }

        switch type {
        case .none:
            break
        case .incoming:
            if let backgroundContent = backgroundNode?.makeBubbleBackground(for: .incoming) {
                backgroundContent.frame = self.bounds
                backgroundContent.isHidden = self.hidesContentForGlass
                self.backgroundContent = backgroundContent
                self.insertSubnode(backgroundContent, at: 0)
            }
        case .outgoing:
            if let backgroundContent = backgroundNode?.makeBubbleBackground(for: .outgoing) {
                backgroundContent.frame = self.bounds
                backgroundContent.isHidden = self.hidesContentForGlass
                self.backgroundContent = backgroundContent
                self.insertSubnode(backgroundContent, at: 0)
            }
        }
    }
        
    
    public func updateFrame(_ value: CGRect, animator: ControlledTransitionAnimator, completion: @escaping () -> Void = {}) {
        if let maskView = self.maskView {
            maskView.updateFrame(CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: value.size.width, height: value.size.height)).insetBy(dx: -maskInset, dy: -maskInset), animator: animator)
        }
        if let backgroundContent = self.backgroundContent {
            animator.updateFrame(layer: backgroundContent.layer, frame: CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: value.size.width, height: value.size.height)), completion: nil)
        }
        animator.updateFrame(layer: self.layer, frame: value, completion: { _ in
            completion()
        })
    }
    
    public func updateFrame(_ value: CGRect, transition: ContainedViewLayoutTransition, completion: @escaping () -> Void = {}) {
        if let maskView = self.maskView {
            maskView.updateFrame(CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: value.size.width, height: value.size.height)).insetBy(dx: -maskInset, dy: -maskInset), transition: transition)
        }
        if let backgroundContent = self.backgroundContent {
            transition.updateFrame(layer: backgroundContent.layer, frame: CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: value.size.width, height: value.size.height)))
        }
        transition.updateFrame(node: self, frame: value, completion: { _ in
            completion()
        })
    }

    public func updateFrame(_ value: CGRect, transition: CombinedTransition, completion: @escaping () -> Void = {}) {
        if let maskView = self.maskView {
            maskView.updateFrame(CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: value.size.width, height: value.size.height)).insetBy(dx: -maskInset, dy: -maskInset), transition: transition)
        }
        if let backgroundContent = self.backgroundContent {
            transition.updateFrame(layer: backgroundContent.layer, frame: CGRect(origin: CGPoint(x: 0.0, y: 0.0), size: CGSize(width: value.size.width, height: value.size.height)))
        }
        transition.updateFrame(layer: self.layer, frame: value, completion: { _ in
            completion()
        })
    }

    public func animateFrom(sourceView: UIView, transition: CombinedTransition) {
        if transition.isAnimated {
            let previousFrame = self.frame
            self.updateFrame(CGRect(origin: CGPoint(x: previousFrame.minX, y: sourceView.frame.minY), size: sourceView.frame.size), transition: .immediate)
            self.updateFrame(previousFrame, transition: transition)

            self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.1)
        }
    }
}
