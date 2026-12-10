import Foundation
import UIKit
import AsyncDisplayKit
import Display
import ComponentFlow
import ComponentDisplayAdapters
import AnimationCache
import MultiAnimationRenderer
import TelegramCore
import AccountContext
import SwiftSignalKit
import EmojiTextAttachmentView
import LokiRng
import TextFormat
import HierarchyTrackingLayer
import PeerInfoPaneNode
import TelegramStringFormatting
import UniversalMediaPlayer

public final class PeerInfoGiftsCoverComponent: Component {
    public let context: AccountContext
    public let peerId: EnginePeer.Id
    public let giftsContext: ProfileGiftsContext
    public let hasBackground: Bool
    public let avatarCenter: CGPoint
    public let avatarSize: CGSize
    public let defaultHeight: CGFloat
    public let avatarTransitionFraction: CGFloat
    public let statusBarHeight: CGFloat
    public let topLeftButtonsSize: CGSize
    public let topRightButtonsSize: CGSize
    public let titleWidth: CGFloat
    /// The title's center on a layout with a side strip (iPhone Duo); nil centers on the full width.
    public let titleCenterX: CGFloat?
    /// Keeps the icons off the navigation buttons and out of a side strip (iPhone Duo).
    public let sideInsets: PeerInfoSideInsets
    public let bottomHeight: CGFloat
    public let action: (ProfileGiftsContext.State.StarGift) -> Void
    /// MARK: VGRAM — item 302: the Settings header draws the gifts as the new profile does (glass bubbles), whatever
    /// the gift style chosen for other profiles.
    public var vgProfileLook: Bool = false
    
    public init(
        context: AccountContext,
        peerId: EnginePeer.Id,
        giftsContext: ProfileGiftsContext,
        hasBackground: Bool,
        avatarCenter: CGPoint,
        avatarSize: CGSize,
        defaultHeight: CGFloat,
        avatarTransitionFraction: CGFloat,
        statusBarHeight: CGFloat,
        topLeftButtonsSize: CGSize,
        topRightButtonsSize: CGSize,
        titleWidth: CGFloat,
        titleCenterX: CGFloat?,
        sideInsets: PeerInfoSideInsets,
        bottomHeight: CGFloat,
        action: @escaping (ProfileGiftsContext.State.StarGift) -> Void
    ) {
        self.context = context
        self.peerId = peerId
        self.giftsContext = giftsContext
        self.hasBackground = hasBackground
        self.avatarCenter = avatarCenter
        self.avatarSize = avatarSize
        self.defaultHeight = defaultHeight
        self.avatarTransitionFraction = avatarTransitionFraction
        self.statusBarHeight = statusBarHeight
        self.topLeftButtonsSize = topLeftButtonsSize
        self.topRightButtonsSize = topRightButtonsSize
        self.titleWidth = titleWidth
        self.titleCenterX = titleCenterX
        self.sideInsets = sideInsets
        self.bottomHeight = bottomHeight
        self.action = action
    }
    
    public static func ==(lhs: PeerInfoGiftsCoverComponent, rhs: PeerInfoGiftsCoverComponent) -> Bool {
        if lhs.context !== rhs.context {
            return false
        }
        if lhs.peerId != rhs.peerId {
            return false
        }
        if lhs.vgProfileLook != rhs.vgProfileLook {
            return false
        }
        if lhs.hasBackground != rhs.hasBackground {
            return false
        }
        if lhs.avatarCenter != rhs.avatarCenter {
            return false
        }
        if lhs.avatarSize != rhs.avatarSize {
            return false
        }
        if lhs.defaultHeight != rhs.defaultHeight {
            return false
        }
        if lhs.avatarTransitionFraction != rhs.avatarTransitionFraction {
            return false
        }
        if lhs.statusBarHeight != rhs.statusBarHeight {
            return false
        }
        if lhs.topLeftButtonsSize != rhs.topLeftButtonsSize {
            return false
        }
        if lhs.topRightButtonsSize != rhs.topRightButtonsSize {
            return false
        }
        if lhs.titleWidth != rhs.titleWidth {
            return false
        }
        if lhs.titleCenterX != rhs.titleCenterX {
            return false
        }
        if lhs.sideInsets != rhs.sideInsets {
            return false
        }
        if lhs.bottomHeight != rhs.bottomHeight {
            return false
        }
        return true
    }
    
    public final class View: UIView, UIGestureRecognizerDelegate {
        // MARK: VGram — gifts as soap bubbles you can grab, fling and spin (like the official app)
        private var vgBodies: [AnyHashable: VGBubbleBody] = [:]
        private var vgDisplayLink: CADisplayLink?
        private var vgLastStep: CFTimeInterval = 0.0
        private var vgDragId: AnyHashable?
        private var vgDragOffset = CGPoint()
        private var vgPanRecognizer: UIPanGestureRecognizer?
        // MARK: VGram — gift style (item 133): how the gifts move, where the avatar is, threads and star lines
        private var vgStyle = "bubbles"
        private var vgAvatarCenter = CGPoint()
        private var vgAvatarRadius: CGFloat = 50.0
        private let vgLinesLayer = CAShapeLayer()
        // MARK: VGRAM — gifts dance to the music (item 183): while a song plays they hop, sway and spin with its loudness
        private var vgDanceDisposable: Disposable?
        private var vgDanceLevel: CGFloat = 0.0
        private var vgDanceLastApply: Double = 0.0
        private var vgDanceLastLevelTime: Double = 0.0
        private var vgDanceSpin: [AnyHashable: CGFloat] = [:]
        private var vgDanceIndex: [AnyHashable: Int] = [:]
        // MARK: VGRAM — gifts in layers (item 184): the gifts sit above the avatar, and a gift that is "behind" gets a
        // round hole where the avatar is, so on a 3D orbit it passes behind and then in front of the avatar
        private var vgDepthLink: CADisplayLink?
        private var vgDepthMasks: [AnyHashable: CAShapeLayer] = [:]
        private var vgDancePipeLevel: CGFloat = 0.0
        private var vgDancePlayingDisposable: Disposable?
        private var vgDanceTimer: Foundation.Timer?

        private var currentSize: CGSize?
        private var component: PeerInfoGiftsCoverComponent?
        private var state: EmptyComponentState?
                
        private var giftsDisposable: Disposable?
        private var gifts: [ProfileGiftsContext.State.StarGift] = []
        private var appliedGiftIds: [Int64] = []
        
        private var iconLayers: [AnyHashable: GiftIconLayer] = [:]
        private var iconPositions: [PositionGenerator.Position] = []
        private let seed = UInt(Date().timeIntervalSince1970)
        
        private let trackingLayer = HierarchyTrackingLayer()
        private var isCurrentlyInHierarchy = false
        
        private var isUpdating = false
        
        override public init(frame: CGRect) {
            super.init(frame: frame)
            
            self.clipsToBounds = true
            
            self.layer.addSublayer(self.trackingLayer)
            self.vgLinesLayer.fillColor = nil
            self.vgLinesLayer.lineWidth = 1.0
            self.vgLinesLayer.lineCap = .round
            self.layer.addSublayer(self.vgLinesLayer)
            
            self.trackingLayer.didEnterHierarchy = { [weak self] in
                guard let self else {
                    return
                }
                self.isCurrentlyInHierarchy = true
                self.updateAnimations()
                self.vgUpdateDisplayLink()
                self.vgStartDance()
                self.vgUpdateDepthLink()
            }
            
            self.trackingLayer.didExitHierarchy = { [weak self] in
                guard let self else {
                    return
                }
                self.isCurrentlyInHierarchy = false
                self.vgUpdateDisplayLink()
                self.vgStopDance()
                self.vgUpdateDepthLink()
            }
            
            self.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.tapped(_:))))
            if vgGiftOrbitsEnabled() {
                let pan = UIPanGestureRecognizer(target: self, action: #selector(self.vgPanned(_:)))
                pan.delegate = self
                pan.maximumNumberOfTouches = 1
                self.addGestureRecognizer(pan)
                self.vgPanRecognizer = pan
                let longPress = UILongPressGestureRecognizer(target: self, action: #selector(self.vgLongPressed(_:)))
                longPress.minimumPressDuration = 0.4
                longPress.delegate = self
                self.addGestureRecognizer(longPress)
            }
        }

        // MARK: VGram — the bubble under a point (the whole bubble, not only the gift inside it)
        private func vgBubbleId(at point: CGPoint) -> AnyHashable? {
            var best: (AnyHashable, CGFloat)?
            for (id, body) in self.vgBodies where body.isActive {
                guard let layer = self.iconLayers[id], layer.opacity > 0.01 else {
                    continue
                }
                let dx = point.x - body.position.x
                let dy = point.y - body.position.y
                let distance = sqrt(dx * dx + dy * dy)
                if distance <= body.radius + 6.0 && (best == nil || distance < best!.1) {
                    best = (id, distance)
                }
            }
            return best?.0
        }

        override public func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            if gestureRecognizer === self.vgPanRecognizer || gestureRecognizer is UILongPressGestureRecognizer {
                return self.vgBubbleId(at: gestureRecognizer.location(in: self)) != nil
            }
            return true
        }

        public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            // While a bubble is held, the page under it does not scroll.
            if gestureRecognizer === self.vgPanRecognizer, otherGestureRecognizer.view is UIScrollView {
                return true
            }
            return false
        }

        public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            return (gestureRecognizer === self.vgPanRecognizer && otherGestureRecognizer is UILongPressGestureRecognizer) || (otherGestureRecognizer === self.vgPanRecognizer && gestureRecognizer is UILongPressGestureRecognizer)
        }

        @objc private func vgPanned(_ recognizer: UIPanGestureRecognizer) {
            let location = recognizer.location(in: self)
            switch recognizer.state {
            case .began:
                guard let id = self.vgBubbleId(at: location), let body = self.vgBodies[id] else {
                    return
                }
                self.vgDragId = id
                body.isDragging = true
                self.vgDragOffset = CGPoint(x: body.position.x - location.x, y: body.position.y - location.y)
                self.vgUpdateDisplayLink()
            case .changed:
                guard let id = self.vgDragId, let body = self.vgBodies[id] else {
                    return
                }
                body.position = CGPoint(x: location.x + self.vgDragOffset.x, y: location.y + self.vgDragOffset.y)
                let velocity = recognizer.velocity(in: self)
                body.velocity = velocity
                // Dragged off-centre, the bubble turns, like a ball rolled under a finger.
                let rx = -self.vgDragOffset.x
                let ry = -self.vgDragOffset.y
                let torque = (rx * velocity.y - ry * velocity.x) / (rx * rx + ry * ry + 300.0)
                body.spin = max(-18.0, min(18.0, body.spin * 0.6 + torque * 0.4))
            case .ended, .cancelled, .failed:
                guard let id = self.vgDragId, let body = self.vgBodies[id] else {
                    return
                }
                self.vgDragId = nil
                body.isDragging = false
                let velocity = recognizer.velocity(in: self)
                let speed = sqrt(velocity.x * velocity.x + velocity.y * velocity.y)
                let factor = speed > 2600.0 ? 2600.0 / speed : 1.0
                body.velocity = CGPoint(x: velocity.x * factor, y: velocity.y * factor)
            default:
                break
            }
        }

        @objc private func vgLongPressed(_ recognizer: UILongPressGestureRecognizer) {
            guard recognizer.state == .began, self.vgDragId == nil, let component = self.component, let id = self.vgBubbleId(at: recognizer.location(in: self)), let iconLayer = self.iconLayers[id], let body = self.vgBodies[id] else {
                return
            }
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            body.spin += 9.0
            component.action(iconLayer.gift)
        }

        private func vgUpdateDisplayLink() {
            let needed = self.isCurrentlyInHierarchy && self.vgBodies.values.contains(where: { $0.isActive })
            if needed, self.vgDisplayLink == nil {
                let link = CADisplayLink(target: VGDisplayLinkTarget(self), selector: #selector(VGDisplayLinkTarget.step(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 24.0, maximum: 30.0, preferred: 30.0)
                link.add(to: .main, forMode: .common)
                self.vgDisplayLink = link
                self.vgLastStep = 0.0
            } else if !needed, let link = self.vgDisplayLink {
                link.invalidate()
                self.vgDisplayLink = nil
            }
            if !needed {
                self.vgLinesLayer.path = nil
            }
        }

        fileprivate func vgStep(_ link: CADisplayLink) {
            let now = link.timestamp
            var dt = self.vgLastStep == 0.0 ? 1.0 / 60.0 : now - self.vgLastStep
            self.vgLastStep = now
            dt = max(1.0 / 240.0, min(1.0 / 30.0, dt))
            let t = CGFloat(CACurrentMediaTime())
            let bodies = self.vgBodies.filter { $0.value.isActive }
            let style = self.vgStyle
            let viewSize = self.bounds.size
            let center = self.vgAvatarCenter
            let count = CGFloat(max(1, bodies.count))
            var depths: [ObjectIdentifier: (CGFloat, CGFloat, CGFloat)] = [:]
            for (_, body) in bodies {
                if style == "bubbles" {
                    if !body.isDragging {
                        // Each bubble drifts slowly around its own place and is pulled back to it by a soft spring.
                        let target = CGPoint(x: body.home.x + 5.0 * sin(t * 0.6 + body.phase), y: body.home.y + 6.0 * cos(t * 0.47 + body.phase * 1.3))
                        let k: CGFloat = 22.0
                        let damping: CGFloat = 4.6
                        body.velocity.x += ((target.x - body.position.x) * k - body.velocity.x * damping) * CGFloat(dt)
                        body.velocity.y += ((target.y - body.position.y) * k - body.velocity.y * damping) * CGFloat(dt)
                        body.position.x += body.velocity.x * CGFloat(dt)
                        body.position.y += body.velocity.y * CGFloat(dt)
                        body.spin += (-body.angle * 7.0 - body.spin * 1.6) * CGFloat(dt)
                    }
                    body.angle += body.spin * CGFloat(dt)
                    continue
                }
                // MARK: VGram — the other gift styles: each gives a moving target, a spring follows it
                var target = body.home
                var scale: CGFloat = 1.0
                var alpha: CGFloat = 1.0
                var z: CGFloat = 0.0
                switch style {
                case "carousel":
                    // A round dance on a tilted ring: nearer gifts are bigger, brighter and in front.
                    let rx = max(90.0, min(viewSize.width / 2.0 - 34.0, self.vgAvatarRadius + 96.0))
                    let ry = rx * 0.3
                    let a = t * 0.32 + CGFloat(body.order) / count * 2.0 * .pi
                    target = CGPoint(x: center.x + rx * cos(a), y: center.y - 8.0 + ry * sin(a))
                    let near = (sin(a) + 1.0) / 2.0
                    scale = 0.74 + 0.36 * near
                    alpha = 0.55 + 0.45 * near
                    z = near
                case "garland":
                    // Ornaments on threads from the top edge, each swinging at the pace of its own length.
                    let length = max(36.0, body.home.y + 4.0)
                    let omega = 1.25 * sqrt(130.0 / length)
                    let theta = 0.17 * sin(t * omega + body.phase)
                    target = CGPoint(x: body.home.x + length * sin(theta), y: -4.0 + length * cos(theta))
                case "constellation":
                    // Stars: a tiny drift in place and a twinkle.
                    target = CGPoint(x: body.home.x + 2.5 * sin(t * 0.5 + body.phase), y: body.home.y + 2.5 * cos(t * 0.43 + body.phase))
                    let twinkle = sin(t * 2.1 + body.phase * 3.0)
                    scale = 1.0 + 0.06 * twinkle
                    alpha = 0.82 + 0.18 * twinkle
                case "rise":
                    // Bubbles in soda: up from the bottom, wobbling, then again from below.
                    let span = viewSize.height + 120.0
                    let speed = 16.0 + 14.0 / max(0.6, body.sizeFactor)
                    let travel = (t * speed + body.phase * 97.0).truncatingRemainder(dividingBy: span)
                    let y = viewSize.height + 60.0 - travel
                    target = CGPoint(x: body.home.x + 14.0 * sin(t * 0.8 + body.phase), y: y)
                    alpha = max(0.0, min(1.0, min(y + 40.0, viewSize.height + 40.0 - y) / 70.0))
                case "heartbeat":
                    // Out from the avatar and back, lub-dub, all together.
                    let p = (t / 1.15).truncatingRemainder(dividingBy: 1.0)
                    let a = (p - 0.08) / 0.05
                    let b = (p - 0.27) / 0.06
                    let beat = exp(-a * a) + 0.6 * exp(-b * b)
                    target = CGPoint(x: center.x + (body.home.x - center.x) * (1.0 + 0.13 * beat), y: center.y + (body.home.y - center.y) * (1.0 + 0.13 * beat))
                    scale = 1.0 + 0.08 * beat
                default:
                    break
                }
                if !body.isDragging {
                    let dx = target.x - body.position.x
                    let dy = target.y - body.position.y
                    if style == "rise" && abs(dy) > viewSize.height * 0.5 {
                        // Wrapped round to the bottom: jump there instead of flying across.
                        body.position = target
                        body.velocity = CGPoint()
                    } else {
                        let k: CGFloat = 60.0
                        let damping: CGFloat = 11.0
                        body.velocity.x += (dx * k - body.velocity.x * damping) * CGFloat(dt)
                        body.velocity.y += (dy * k - body.velocity.y * damping) * CGFloat(dt)
                        body.position.x += body.velocity.x * CGFloat(dt)
                        body.position.y += body.velocity.y * CGFloat(dt)
                    }
                    body.spin += (-body.angle * 7.0 - body.spin * 1.6) * CGFloat(dt)
                }
                body.angle += body.spin * CGFloat(dt)
                depths[ObjectIdentifier(body)] = (scale, alpha, z)
            }
            if style != "bubbles" {
                // Threads for the ornaments, dotted lines between the stars.
                let ordered = bodies.values.sorted(by: { $0.order < $1.order })
                if style == "garland" {
                    let path = CGMutablePath()
                    for body in ordered {
                        let anchorX = body.home.x
                        let dx = body.position.x - anchorX
                        let dy = body.position.y + 4.0
                        let length = max(1.0, sqrt(dx * dx + dy * dy))
                        let topOffset = body.radius * 0.85
                        path.move(to: CGPoint(x: anchorX, y: -4.0))
                        path.addLine(to: CGPoint(x: body.position.x - dx / length * topOffset, y: body.position.y - dy / length * topOffset))
                    }
                    self.vgLinesLayer.strokeColor = UIColor(white: 1.0, alpha: 0.5).cgColor
                    self.vgLinesLayer.lineDashPattern = nil
                    self.vgLinesLayer.path = path
                } else if style == "constellation", ordered.count > 1 {
                    let path = CGMutablePath()
                    for i in 0 ..< ordered.count {
                        let next = (i + 1) % ordered.count
                        if next == 0 && ordered.count < 3 {
                            break
                        }
                        path.move(to: ordered[i].position)
                        path.addLine(to: ordered[next].position)
                    }
                    self.vgLinesLayer.strokeColor = UIColor(white: 1.0, alpha: 0.32).cgColor
                    self.vgLinesLayer.lineDashPattern = [2.0, 4.0]
                    self.vgLinesLayer.path = path
                } else {
                    self.vgLinesLayer.path = nil
                }
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                for (id, body) in bodies {
                    if let layer = self.iconLayers[id], let depth = depths[ObjectIdentifier(body)] {
                        layer.position = body.position
                        layer.updateRotation(body.baseAngle + body.angle, transition: .immediate)
                        let s = body.sizeFactor * depth.0
                        layer.transform = CATransform3DMakeScale(s, s, 1.0)
                        layer.opacity = Float(depth.1)
                        layer.zPosition = depth.2
                    }
                }
                CATransaction.commit()
                return
            }
            self.vgLinesLayer.path = nil
            // Bubbles push each other apart instead of passing through.
            let list = Array(bodies.values)
            if list.count > 1 {
                for i in 0 ..< list.count - 1 {
                    for j in (i + 1) ..< list.count {
                        let a = list[i]
                        let b = list[j]
                        let dx = b.position.x - a.position.x
                        let dy = b.position.y - a.position.y
                        let distance = max(0.001, sqrt(dx * dx + dy * dy))
                        let minDistance = (a.radius + b.radius) * 0.9
                        if distance < minDistance {
                            let overlap = (minDistance - distance)
                            let nx = dx / distance
                            let ny = dy / distance
                            let aShare: CGFloat = a.isDragging ? 0.0 : (b.isDragging ? 1.0 : 0.5)
                            let bShare: CGFloat = 1.0 - aShare
                            a.position.x -= nx * overlap * aShare
                            a.position.y -= ny * overlap * aShare
                            b.position.x += nx * overlap * bShare
                            b.position.y += ny * overlap * bShare
                            let relative = (b.velocity.x - a.velocity.x) * nx + (b.velocity.y - a.velocity.y) * ny
                            if relative < 0.0 {
                                let impulse = -relative * 0.8
                                a.velocity.x -= nx * impulse * aShare
                                a.velocity.y -= ny * impulse * aShare
                                b.velocity.x += nx * impulse * bShare
                                b.velocity.y += ny * impulse * bShare
                                a.spin += (nx * b.velocity.y - ny * b.velocity.x) * 0.002
                                b.spin -= (nx * a.velocity.y - ny * a.velocity.x) * 0.002
                            }
                        }
                    }
                }
            }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (id, body) in bodies {
                if let layer = self.iconLayers[id] {
                    layer.position = body.position
                    layer.updateRotation(body.baseAngle + body.angle, transition: .immediate)
                }
            }
            CATransaction.commit()
        }
        
        required public init?(coder aDecoder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }
        
        private func vgUpdateDepthLink() {
            let needed = self.isCurrentlyInHierarchy && !self.iconLayers.isEmpty
            if needed, self.vgDepthLink == nil {
                let link = CADisplayLink(target: VGDepthLinkTarget(self), selector: #selector(VGDepthLinkTarget.step))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 20.0, maximum: 30.0, preferred: 30.0)
                link.add(to: .main, forMode: .common)
                self.vgDepthLink = link
            } else if !needed, let link = self.vgDepthLink {
                link.invalidate()
                self.vgDepthLink = nil
            }
        }

        fileprivate func vgDepthStep() {
            let avatarCenter = self.vgAvatarCenter
            let avatarRadius = self.vgAvatarRadius
            let layered = vgGiftOrbitsEnabled()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            for (id, layer) in self.iconLayers {
                let presentation = layer.presentation() ?? layer
                let index: Int
                if let value = self.vgDanceIndex[id] {
                    index = value
                } else {
                    index = self.vgDanceIndex.count
                    self.vgDanceIndex[id] = index
                }
                // In front: nearer on an orbit, or every second gift when the gifts stand still
                let z = presentation.zPosition
                let inFront: Bool
                if !layered {
                    inFront = false
                } else if abs(z) > 0.05 {
                    inFront = z > 0.0
                } else {
                    inFront = index % 2 == 1
                }
                let transform = presentation.transform
                let scale = max(0.05, sqrt(transform.m11 * transform.m11 + transform.m12 * transform.m12))
                let size = layer.bounds.size
                let reach = max(size.width, size.height) * 0.75 * scale
                let dx = avatarCenter.x - presentation.position.x
                let dy = avatarCenter.y - presentation.position.y
                let overlaps = avatarRadius > 1.0 && sqrt(dx * dx + dy * dy) < avatarRadius + reach
                if inFront || !overlaps {
                    if layer.mask != nil {
                        layer.mask = nil
                    }
                    continue
                }
                let mask: CAShapeLayer
                if let current = self.vgDepthMasks[id] {
                    mask = current
                } else {
                    mask = CAShapeLayer()
                    mask.fillRule = .evenOdd
                    mask.fillColor = UIColor.white.cgColor
                    self.vgDepthMasks[id] = mask
                }
                let local = CGPoint(x: dx / scale + size.width / 2.0, y: dy / scale + size.height / 2.0)
                let radius = avatarRadius / scale
                let path = CGMutablePath()
                path.addRect(CGRect(origin: .zero, size: size).insetBy(dx: -size.width * 2.0, dy: -size.height * 2.0))
                path.addEllipse(in: CGRect(x: local.x - radius, y: local.y - radius, width: radius * 2.0, height: radius * 2.0))
                mask.frame = CGRect(origin: .zero, size: size)
                mask.path = path
                if layer.mask !== mask {
                    layer.mask = mask
                }
            }
            CATransaction.commit()
        }

        private func vgStartDance() {
            guard self.vgDanceDisposable == nil, let component = self.component, (UserDefaults.standard.object(forKey: "vadogram.giftsDance") as? Bool) ?? true else {
                return
            }
            // The real loudness of what is playing, when the player reports it
            self.vgDanceDisposable = (vgPlaybackLevelPipe.signal()
            |> deliverOnMainQueue).start(next: { [weak self] level in
                guard let self else {
                    return
                }
                self.vgDancePipeLevel = CGFloat(level)
                self.vgDanceLastLevelTime = CACurrentMediaTime()
            })
            // While a song plays the gifts move on a steady clock; without the loudness they keep a beat of their own
            self.vgDancePlayingDisposable = (component.context.sharedContext.mediaManager.globalMediaPlayerState
            |> map { value -> Bool in
                guard let value, value.2 == .music, case let .state(state) = value.1, case .playing = state.status.status else {
                    return false
                }
                return true
            }
            |> distinctUntilChanged
            |> deliverOnMainQueue).start(next: { [weak self] playing in
                guard let self else {
                    return
                }
                self.vgDanceTimer?.invalidate()
                self.vgDanceTimer = nil
                if playing {
                    let timer = Foundation.Timer(timeInterval: 1.0 / 30.0, repeats: true, block: { [weak self] _ in
                        self?.vgDanceTick()
                    })
                    RunLoop.main.add(timer, forMode: .common)
                    self.vgDanceTimer = timer
                } else {
                    self.vgDanceLevel = 0.0
                    for (_, layer) in self.iconLayers {
                        layer.vgDance(level: 0.0, time: 0.0, index: 0, spin: 0.0)
                    }
                }
            })
        }

        private func vgDanceTick() {
            let now = CACurrentMediaTime()
            let level: CGFloat
            if now - self.vgDanceLastLevelTime < 0.3 {
                level = self.vgDancePipeLevel
            } else {
                // 120 beats a minute: a sharp hit on each beat that fades before the next
                let phase = (now * 2.0).truncatingRemainder(dividingBy: 1.0)
                level = CGFloat(0.75 * pow(1.0 - phase, 3.0))
            }
            self.vgDance(level: level)
        }

        private func vgStopDance() {
            self.vgDanceDisposable?.dispose()
            self.vgDanceDisposable = nil
            self.vgDancePlayingDisposable?.dispose()
            self.vgDancePlayingDisposable = nil
            self.vgDanceTimer?.invalidate()
            self.vgDanceTimer = nil
            self.vgDanceLevel = 0.0
            for (_, layer) in self.iconLayers {
                layer.vgDance(level: 0.0, time: 0.0, index: 0, spin: 0.0)
            }
        }

        private func vgDance(level: CGFloat) {
            let now = CACurrentMediaTime()
            // Quick rise on a beat, slower fall, like a level meter
            let target = min(1.0, max(0.0, level) * 1.6)
            self.vgDanceLevel = target > self.vgDanceLevel ? target : self.vgDanceLevel * 0.86 + target * 0.14
            guard now - self.vgDanceLastApply > 1.0 / 40.0 else {
                return
            }
            self.vgDanceLastApply = now
            for (id, layer) in self.iconLayers {
                let index: Int
                if let value = self.vgDanceIndex[id] {
                    index = value
                } else {
                    index = self.vgDanceIndex.count
                    self.vgDanceIndex[id] = index
                }
                let spin = (self.vgDanceSpin[id] ?? 0.0) + self.vgDanceLevel * 0.09 * (index % 2 == 0 ? 1.0 : -1.0)
                self.vgDanceSpin[id] = spin.truncatingRemainder(dividingBy: CGFloat.pi * 2.0)
                layer.vgDance(level: self.vgDanceLevel, time: CGFloat(now), index: index, spin: self.vgDanceSpin[id] ?? 0.0)
            }
        }

        deinit {
            self.vgDepthLink?.invalidate()
            self.vgDanceDisposable?.dispose()
            self.vgDancePlayingDisposable?.dispose()
            self.vgDanceTimer?.invalidate()
            self.giftsDisposable?.dispose()
        }
        
        @objc private func tapped(_ gestureRecognizer: UITapGestureRecognizer) {
            guard let component = self.component else {
                return
            }
            let location = gestureRecognizer.location(in: self)
            if let id = self.vgBubbleId(at: location), let iconLayer = self.iconLayers[id] {
                component.action(iconLayer.gift)
                return
            }
            for (_, iconLayer) in self.iconLayers {
                if iconLayer.frame.contains(location) {
                    component.action(iconLayer.gift)
                    break
                }
            }
        }
        
        private var accessibilityGiftElements: [AnyHashable: GiftAccessibilityElement] = [:]
        
        /// VoiceOver: the collectible gifts on the cover are buttons (a tap opens the gift), named as the gift screen
        /// names them ("Title #number"); other gifts are decoration. Elements are kept per gift so focus survives.
        override public var accessibilityElements: [Any]? {
            get {
                guard let component = self.component else {
                    return []
                }
                let dateTimeFormat = component.context.sharedContext.currentPresentationData.with { $0 }.dateTimeFormat
                var elements: [(frame: CGRect, element: GiftAccessibilityElement)] = []
                var validIds = Set<AnyHashable>()
                for (id, iconLayer) in self.iconLayers {
                    guard case let .unique(gift) = iconLayer.gift.gift, iconLayer.opacity > 0.01, self.bounds.intersects(iconLayer.frame) else {
                        continue
                    }
                    validIds.insert(id)
                    let element: GiftAccessibilityElement
                    if let current = self.accessibilityGiftElements[id] {
                        element = current
                    } else {
                        element = GiftAccessibilityElement(accessibilityContainer: self)
                        self.accessibilityGiftElements[id] = element
                    }
                    element.accessibilityLabel = "\(gift.title) #\(formatCollectibleNumber(gift.number, dateTimeFormat: dateTimeFormat))"
                    element.accessibilityTraits = .button
                    element.accessibilityFrameInContainerSpace = iconLayer.frame
                    let starGift = iconLayer.gift
                    element.activate = { [weak self] in
                        guard let self, let component = self.component else {
                            return false
                        }
                        component.action(starGift)
                        return true
                    }
                    elements.append((iconLayer.frame, element))
                }
                for id in self.accessibilityGiftElements.keys where !validIds.contains(id) {
                    self.accessibilityGiftElements.removeValue(forKey: id)
                }
                elements.sort(by: { lhs, rhs in
                    if lhs.frame.minY != rhs.frame.minY {
                        return lhs.frame.minY < rhs.frame.minY
                    }
                    return lhs.frame.minX < rhs.frame.minX
                })
                return elements.map(\.element)
            } set(value) {
            }
        }
        
        public override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            if self.vgBubbleId(at: point) != nil {
                return true
            }
            for (_, iconLayer) in self.iconLayers {
                if iconLayer.frame.contains(point) {
                    return true
                }
            }
            return false
        }
        
        func updateAnimations() {
            var index = 0
            for (_, iconLayer) in self.iconLayers {
                if self.isCurrentlyInHierarchy {
                    iconLayer.startAnimations(index: index)
                }
                index += 1
            }
        }
        
        private var scheduledAnimateIn = false
        public func willAnimateIn() {
            self.scheduledAnimateIn = true
            for (_, layer) in self.iconLayers {
                layer.opacity = 0.0
            }
        }
        
        public func animateIn() {
            guard let _ = self.currentSize, let component = self.component else {
                return
            }
            self.scheduledAnimateIn = false
            
            for (_, layer) in self.iconLayers {
                layer.opacity = 1.0
                layer.animatePosition(
                    from: component.avatarCenter,
                    to: layer.position,
                    duration: 0.4,
                    timingFunction: kCAMediaTimingFunctionSpring
                )
            }
        }
    
        func update(component: PeerInfoGiftsCoverComponent, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
            self.isUpdating = true
            defer {
                self.isUpdating = false
            }
            
            let previousComponent = self.component
            self.component = component
            if self.isCurrentlyInHierarchy {
                self.vgStartDance()
            }
            defer {
                self.vgUpdateDepthLink()
            }
            self.state = state
            
            let previousCurrentSize = self.currentSize
            self.currentSize = availableSize
                    
            let iconSize = CGSize(width: 32.0, height: 32.0)
            
            let giftIds = self.gifts.map { gift in
                if case let .unique(gift) = gift.gift {
                    return gift.id
                } else {
                    return 0
                }
            }
            
            if !giftIds.isEmpty && (self.iconPositions.isEmpty || previousCurrentSize?.width != availableSize.width || (previousComponent != nil && (previousComponent?.sideInsets.stripLeft != component.sideInsets.stripLeft || previousComponent?.sideInsets.stripRight != component.sideInsets.stripRight)) || (previousComponent != nil && previousComponent?.hasBackground != component.hasBackground) || self.appliedGiftIds != giftIds) {
                var avatarCenter = component.avatarCenter
                if avatarCenter.y < 0.0 {
                    avatarCenter.y = component.statusBarHeight + 75.0
                }
                
                var excludeRects: [CGRect] = []
                if component.statusBarHeight > 0.0 {
                    excludeRects.append(CGRect(origin: .zero, size: CGSize(width: availableSize.width, height: component.statusBarHeight + 4.0)))
                }
                excludeRects.append(contentsOf: peerInfoGiftsCoverSideExclusionRects(width: availableSize.width, height: component.defaultHeight, statusBarHeight: component.statusBarHeight, topLeftButtonsSize: component.topLeftButtonsSize, topRightButtonsSize: component.topRightButtonsSize, sideInsets: component.sideInsets))
                excludeRects.append(CGRect(origin: CGPoint(x: component.titleCenterX.map { floor($0 - component.titleWidth / 2.0) } ?? floor((availableSize.width - component.titleWidth) / 2.0), y: avatarCenter.y + component.avatarSize.height / 2.0 + 6.0), size: CGSize(width: component.titleWidth, height: 100.0)))
                if component.bottomHeight > 0.0 {
                    excludeRects.append(CGRect(origin: CGPoint(x: 0.0, y: component.defaultHeight - component.bottomHeight), size: CGSize(width: availableSize.width, height: component.bottomHeight)))
                }
                                                
                let positionGenerator = PositionGenerator(
                    containerSize: CGSize(width: availableSize.width, height: component.defaultHeight),
                    centerFrame: component.avatarSize.centered(around: avatarCenter),
                    exclusionZones: excludeRects,
                    minimumDistance: 42.0,
                    edgePadding: 5.0,
                    seed: self.seed
                )
                
                self.iconPositions = positionGenerator.generatePositions(count: 12, itemSize: iconSize)
            }
            self.appliedGiftIds = giftIds
            
            if self.giftsDisposable == nil {
                self.giftsDisposable = combineLatest(
                    queue: Queue.mainQueue(),
                    component.giftsContext.state,
                    component.context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: component.peerId))
                    |> map { peer -> Int64? in
                        if case let .user(user) = peer, case let .starGift(id, _, _, _, _, _, _, _, _) = user.emojiStatus?.content {
                            return id
                        }
                        return nil
                    }
                    |> distinctUntilChanged
                ).start(next: { [weak self] state, giftStatusId in
                    guard let self else {
                        return
                    }
                    
                    let pinnedGifts = state.gifts.filter { gift in
                        if gift.pinnedToTop {
                            if case let .unique(uniqueGift) = gift.gift {
                                return uniqueGift.id != giftStatusId
                            }
                        }
                        return false
                    }
                    self.gifts = pinnedGifts
                    
                    if !self.isUpdating {
                        self.state?.updated(transition: .spring(duration: 0.4))
                    }
                })
            }
                                                                          
            self.vgStyle = component.vgProfileLook ? "bubbles" : (UserDefaults.standard.string(forKey: "vadogram.giftStyle") ?? "bubbles")
            vgGiftForceGlass = component.vgProfileLook
            defer { vgGiftForceGlass = false }
            self.vgAvatarCenter = component.avatarCenter
            self.vgAvatarRadius = component.avatarSize.width / 2.0
            var validIds = Set<AnyHashable>()
            var index = 0
            for gift in self.gifts.prefix(12) {
                guard index < self.iconPositions.count else {
                    break
                }
                let id: AnyHashable
                if case let .unique(uniqueGift) = gift.gift {
                    id = uniqueGift.slug
                } else {
                    id = index
                }
                validIds.insert(id)
                
                var iconTransition = transition
                let iconPosition = self.iconPositions[index]
                let iconLayer: GiftIconLayer
                if let current = self.iconLayers[id] {
                    iconLayer = current
                } else {
                    iconTransition = .immediate
                    iconLayer = GiftIconLayer(context: component.context, gift: gift, size: iconSize, glowing: component.hasBackground)
                    self.iconLayers[id] = iconLayer
                    self.layer.addSublayer(iconLayer)
                    
                    if self.scheduledAnimateIn {
                        iconLayer.opacity = 0.0
                    } else {
                        iconLayer.animateAlpha(from: 0.0, to: 1.0, duration: 0.2)
                        iconLayer.animateScale(from: 0.01, to: 1.0, duration: 0.2)
                    }
                    
                    iconLayer.startAnimations(index: index)
                }
                iconLayer.glowing = component.hasBackground
                
                let itemDistanceFraction = max(0.0, min(0.5, (iconPosition.distance - component.avatarSize.width / 2.0) / 144.0))
                let itemScaleFraction = patternScaleValueAt(fraction: min(1.0, component.avatarTransitionFraction * 1.33), t: itemDistanceFraction, reverse: false)
               
                func interpolatePosition(from: PositionGenerator.Position, to: PositionGenerator.Position, t: CGFloat) -> PositionGenerator.Position {
                    let clampedT = max(0, min(1, t))
                    
                    let interpolatedDistance = from.distance + (to.distance - from.distance) * clampedT
                    let interpolatedAngle = from.angle + (to.angle - from.angle) * clampedT
                    
                    return PositionGenerator.Position(distance: interpolatedDistance, angle: interpolatedAngle, scale: from.scale)
                }
                
                let toAngle: CGFloat = .pi * 0.18
                let centerPosition = PositionGenerator.Position(distance: 0.0, angle: iconPosition.angle + toAngle, scale: iconPosition.scale)
                let effectivePosition = interpolatePosition(from: iconPosition, to: centerPosition, t: itemScaleFraction)
                let effectiveAngle = toAngle * itemScaleFraction
                
                let absolutePosition = getAbsolutePosition(position: effectivePosition, centerPoint: component.avatarCenter)
                
                iconTransition.setBounds(layer: iconLayer, bounds: CGRect(origin: .zero, size: iconSize))
                if vgGiftOrbitsEnabled() {
                    // MARK: VGram — soap bubbles of different sizes in the free places around the avatar (clear of the
                    // name, the number and the buttons). The display link moves them; here they only get their place.
                    iconLayer.vgSetOrbit(center: nil, radiusX: 0.0, radiusY: 0.0, duration: 0.0, phase: 0.0, clockwise: true)
                    let body: VGBubbleBody
                    if let current = self.vgBodies[id] {
                        body = current
                    } else {
                        body = VGBubbleBody(sizeFactor: vgBubbleSizeFactors[index % vgBubbleSizeFactors.count], phase: CGFloat(index) * 1.7)
                        self.vgBodies[id] = body
                    }
                    let scale = body.sizeFactor * (1.0 - itemScaleFraction)
                    body.order = index
                    body.home = absolutePosition
                    body.radius = iconSize.width * 0.75 * body.sizeFactor
                    body.baseAngle = effectiveAngle
                    let isActive = itemScaleFraction < 0.001 && !self.scheduledAnimateIn
                    if !body.isPlaced || !isActive {
                        body.position = absolutePosition
                        body.velocity = CGPoint()
                        body.isPlaced = true
                    }
                    body.isActive = isActive
                    if !isActive {
                        self.vgLinesLayer.path = nil
                        iconLayer.zPosition = 0.0
                    }
                    if !isActive || self.vgDisplayLink == nil {
                        iconTransition.setPosition(layer: iconLayer, position: body.position)
                        iconLayer.updateRotation(effectiveAngle + body.angle, transition: iconTransition)
                    }
                    iconTransition.setScale(layer: iconLayer, scale: scale)
                    if !self.scheduledAnimateIn {
                        iconTransition.setAlpha(layer: iconLayer, alpha: 1.0 - itemScaleFraction)
                    }
                } else {
                    iconLayer.vgSetOrbit(center: nil, radiusX: 0.0, radiusY: 0.0, duration: 0.0, phase: 0.0, clockwise: true)
                    iconTransition.setPosition(layer: iconLayer, position: absolutePosition)
                    iconLayer.updateRotation(effectiveAngle, transition: iconTransition)
                    iconTransition.setScale(layer: iconLayer, scale: iconPosition.scale * (1.0 - itemScaleFraction))
                    
                    if !self.scheduledAnimateIn {
                        iconTransition.setAlpha(layer: iconLayer, alpha: 1.0 - itemScaleFraction)
                    }
                }
                
                index += 1
            }
            
            var removeIds: [AnyHashable] = []
            for (id, layer) in self.iconLayers {
                if !validIds.contains(id) {
                    removeIds.append(id)
                    layer.animateScale(from: 1.0, to: 0.01, duration: 0.25, removeOnCompletion: false)
                    layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.25, removeOnCompletion: false, completion: { _ in
                        layer.removeFromSuperlayer()
                    })
                }
            }
            for id in removeIds {
                self.iconLayers.removeValue(forKey: id)
                self.vgBodies.removeValue(forKey: id)
            }
            for id in Array(self.vgBodies.keys) where self.iconLayers[id] == nil {
                self.vgBodies.removeValue(forKey: id)
            }
            self.vgUpdateDisplayLink()
            return availableSize
        }
    }
    
    public func makeView() -> View {
        return View(frame: CGRect())
    }
    
    public func update(view: View, availableSize: CGSize, state: EmptyComponentState, environment: Environment<Empty>, transition: ComponentTransition) -> CGSize {
        return view.update(component: self, availableSize: availableSize, state: state, environment: environment, transition: transition)
    }
}

private var shadowImage: UIImage? = {
    return generateImage(CGSize(width: 44.0, height: 44.0), rotatedContext: { size, context in
        context.clear(CGRect(origin: .zero, size: size))
        
        var locations: [CGFloat] = [0.0, 0.3, 1.0]
        let colors: [CGColor] = [UIColor(rgb: 0xffffff, alpha: 0.65).cgColor, UIColor(rgb: 0xffffff, alpha: 0.65).cgColor, UIColor(rgb: 0xffffff, alpha: 0.0).cgColor]
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: &locations)!
        context.drawRadialGradient(gradient, startCenter: CGPoint(x: size.width / 2.0, y: size.height / 2.0), startRadius: 0.0, endCenter: CGPoint(x: size.width / 2.0, y: size.height / 2.0), endRadius: size.width / 2.0, options: .drawsAfterEndLocation)
    })
}()

private final class StarsEffectLayer: SimpleLayer {
    private let emitterLayer = CAEmitterLayer()
    
    override init() {
        super.init()
        
        self.addSublayer(self.emitterLayer)
    }
    
    override init(layer: Any) {
        super.init(layer: layer)
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    func setup(color: UIColor, size: CGSize) {
        self.color = color
        
        let emitter = CAEmitterCell()
        emitter.name = "emitter"
        emitter.contents = UIImage(bundleImageName: "Premium/Stars/Particle")?.cgImage
        emitter.birthRate = 8.0
        emitter.lifetime = 2.0
        emitter.velocity = 0.1
        emitter.scale = (size.width / 40.0) * 0.12
        emitter.scaleRange = 0.02
        emitter.alphaRange = 0.1
        emitter.emissionRange = .pi * 2.0
        
        let staticColors: [Any] = [
            color.withAlphaComponent(0.0).cgColor,
            color.withAlphaComponent(0.58).cgColor,
            color.withAlphaComponent(0.58).cgColor,
            color.withAlphaComponent(0.0).cgColor
        ]
        let staticColorBehavior = CAEmitterCell.createEmitterBehavior(type: "colorOverLife")
        staticColorBehavior.setValue(staticColors, forKey: "colors")
        emitter.setValue([staticColorBehavior], forKey: "emitterBehaviors")
        self.emitterLayer.emitterCells = [emitter]
    }
    
    private var color: UIColor?
        
    func update(color: UIColor, size: CGSize) {
        if self.color != color {
            self.setup(color: color, size: size)
        }
        self.emitterLayer.seed = UInt32.random(in: .min ..< .max)
        self.emitterLayer.emitterShape = .circle
        self.emitterLayer.emitterSize = size
        self.emitterLayer.emitterMode = .surface
        self.emitterLayer.frame = CGRect(origin: .zero, size: size)
        self.emitterLayer.emitterPosition = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
    }
}

private class GiftIconLayer: SimpleLayer {
    private let context: AccountContext
    let gift: ProfileGiftsContext.State.StarGift
    private let size: CGSize
    var glowing: Bool {
        didSet {
            self.shadowLayer.opacity = self.glowing ? 1.0 : 0.0
            
            let color: UIColor
            if self.glowing {
                color = .white
            } else if let layerTintColor = self.shadowLayer.layerTintColor {
                color = UIColor(cgColor: layerTintColor)
            } else {
                color = .white
            }
            
            let side = floor(self.size.width * 1.25)
            let starsFrame = CGSize(width: side, height: side).centered(in: CGRect(origin: .zero, size: self.size))
            self.starsLayer.frame = starsFrame
            self.starsLayer.update(color: color, size: starsFrame.size)
        }
    }
    
    let shadowLayer = SimpleLayer()
    let starsLayer = StarsEffectLayer()
    let animationLayer: InlineStickerItemLayer
    // MARK: VGram — glass sphere around the gift (body behind it, shine in front)
    let vgSphereBackLayer = SimpleLayer()
    let vgSphereFrontLayer = SimpleLayer()
    private var vgOrbitKey: String?
    // MARK: VGram — how big the shell is next to the gift (item 159: each shell has its own size)
    private var vgShellScale: CGFloat = 1.5

    func vgSetupSphere(color: UIColor) {
        guard vgGiftForceGlass || vgGiftOrbitsEnabled() else {
            return
        }
        let shell = vgGiftForceGlass ? "glass" : vgGiftShell()
        var tint = color
        // A gift without a backdrop has no colour of its own (white): it takes one from a soft palette instead,
        // the same for the same gift, so the glow never disappears on a light header.
        var r: CGFloat = 1.0, g: CGFloat = 1.0, b: CGFloat = 1.0, a: CGFloat = 1.0
        if tint.getRed(&r, green: &g, blue: &b, alpha: &a), r > 0.92, g > 0.92, b > 0.92 {
            let palette: [UInt32] = [0xff6b8b, 0x5ac8fa, 0xffb340, 0x34c759, 0xaf52de, 0xff9f0a, 0x30b0c7, 0xff375f]
            var hash: Int64 = 0
            switch self.gift.gift {
            case let .generic(gift):
                hash = gift.id
            case let .unique(gift):
                hash = gift.id
            }
            tint = UIColor(rgb: palette[Int(UInt64(bitPattern: hash) % UInt64(palette.count))])
        }
        self.vgShellScale = vgGiftShellScale(shell)
        let side = floor(self.size.width * self.vgShellScale)
        let images: (back: UIImage?, front: UIImage?)
        if shell == "glass" {
            images = vgGlassSphereImages(side: side, tint: color)
        } else {
            images = vgGiftShellImages(shell: shell, side: side, giftSide: self.size.width, tint: tint)
        }
        self.vgSphereBackLayer.contents = images.back?.cgImage
        self.vgSphereFrontLayer.contents = images.front?.cgImage
        self.insertSublayer(self.vgSphereBackLayer, below: self.animationLayer)
        self.addSublayer(self.vgSphereFrontLayer)
        // Sparkles belong to the glass bubble and the glow shells; the bare and frame shells stay clean.
        self.starsLayer.isHidden = shell == "bare" || shell == "frame"
    }

    /// Moves the layer along an ellipse with Core Animation (no work per frame on the CPU). The phase follows the
    /// clock, so re-adding the animation while the header collapses keeps the planet where it was.
    func vgSetOrbit(center: CGPoint?, radiusX: CGFloat, radiusY: CGFloat, duration: Double, phase: Double, clockwise: Bool) {
        guard let center, duration > 0.0, radiusX > 0.5 else {
            if self.vgOrbitKey != nil {
                self.removeAnimation(forKey: "vgOrbit")
                self.removeAnimation(forKey: "vgOrbitScale")
                self.removeAnimation(forKey: "vgOrbitZ")
                self.vgOrbitKey = nil
            }
            return
        }
        let key = "\(Int(center.x)):\(Int(center.y)):\(Int(radiusX * 2.0)):\(duration):\(phase)"
        if self.vgOrbitKey == key {
            return
        }
        self.vgOrbitKey = key
        let steps = 72
        var points: [NSValue] = []
        var scales: [NSNumber] = []
        var zs: [NSNumber] = []
        for i in 0 ... steps {
            let t = Double(i) / Double(steps)
            let angle = (clockwise ? 1.0 : -1.0) * t * 2.0 * Double.pi
            let x = center.x + radiusX * CGFloat(cos(angle))
            let y = center.y + radiusY * CGFloat(sin(angle))
            points.append(NSValue(cgPoint: CGPoint(x: x, y: y)))
            // Lower half is "closer": a little bigger and in front of the farther planets.
            let depth = CGFloat(sin(angle))
            scales.append(NSNumber(value: Double(0.86 + 0.14 * depth)))
            zs.append(NSNumber(value: Double(depth * 10.0)))
        }
        let now = CACurrentMediaTime()
        let offset = (now / duration + phase).truncatingRemainder(dividingBy: 1.0) * duration

        let position = CAKeyframeAnimation(keyPath: "position")
        position.values = points
        position.calculationMode = .linear
        position.duration = duration
        position.repeatCount = .infinity
        position.timeOffset = offset
        position.beginTime = now
        position.isRemovedOnCompletion = false
        self.add(position, forKey: "vgOrbit")

        let scale = CAKeyframeAnimation(keyPath: "sublayerTransform.scale")
        scale.values = scales
        scale.calculationMode = .linear
        scale.duration = duration
        scale.repeatCount = .infinity
        scale.timeOffset = offset
        scale.beginTime = now
        scale.isRemovedOnCompletion = false
        self.add(scale, forKey: "vgOrbitScale")

        let z = CAKeyframeAnimation(keyPath: "zPosition")
        z.values = zs
        z.calculationMode = .linear
        z.duration = duration
        z.repeatCount = .infinity
        z.timeOffset = offset
        z.beginTime = now
        z.isRemovedOnCompletion = false
        self.add(z, forKey: "vgOrbitZ")
    }
    
    override init(layer: Any) {
        guard let layer = layer as? GiftIconLayer else {
            fatalError()
        }
                
        let context = layer.context
        let gift = layer.gift
        let size = layer.size
        let glowing = layer.glowing
        
        var file: TelegramMediaFile?
        var color: UIColor = .white
        switch gift.gift {
        case let .generic(gift):
            file = gift.file
        case let .unique(gift):
            for attribute in gift.attributes {
                if case let .model(_, fileValue, _, _) = attribute {
                    file = fileValue
                } else if case let .backdrop(_, _, innerColor, _, _, _, _) = attribute {
                    color = UIColor(rgb: UInt32(bitPattern: innerColor))
                }
            }
        }
        
        let emoji = ChatTextInputTextCustomEmojiAttribute(
            interactivelySelectedFromPackId: nil,
            fileId: file?.fileId.id ?? 0,
            file: file
        )
        self.animationLayer = InlineStickerItemLayer(
            context: .account(context),
            userLocation: .other,
            attemptSynchronousLoad: false,
            emoji: emoji,
            file: file,
            cache: context.animationCache,
            renderer: context.animationRenderer,
            unique: true,
            placeholderColor: UIColor.white.withAlphaComponent(0.2),
            pointSize: CGSize(width: size.width * 2.0, height: size.height * 2.0),
            loopCount: 1
        )
        
        self.shadowLayer.contents = shadowImage?.cgImage
        self.shadowLayer.layerTintColor = color.cgColor
        self.shadowLayer.opacity = glowing ? 1.0 : 0.0
        
        self.context = context
        self.gift = gift
        self.size = size
        self.glowing = glowing
        
        super.init()
        
        let side = floor(size.width * 1.25)
        let starsFrame = CGSize(width: side, height: side).centered(in: CGRect(origin: .zero, size: size))
        self.starsLayer.frame = starsFrame
        self.starsLayer.update(color: glowing ? .white : color, size: starsFrame.size)
        
        self.addSublayer(self.shadowLayer)
        self.addSublayer(self.starsLayer)
        self.addSublayer(self.animationLayer)
        self.vgSetupSphere(color: color)
    }
    
    init(
        context: AccountContext,
        gift: ProfileGiftsContext.State.StarGift,
        size: CGSize,
        glowing: Bool
    ) {
        self.context = context
        self.gift = gift
        self.size = size
        self.glowing = glowing
        
        var file: TelegramMediaFile?
        var color: UIColor = .white
        switch gift.gift {
        case let .generic(gift):
            file = gift.file
        case let .unique(gift):
            for attribute in gift.attributes {
                if case let .model(_, fileValue, _, _) = attribute {
                    file = fileValue
                } else if case let .backdrop(_, _, innerColor, _, _, _, _) = attribute {
                    color = UIColor(rgb: UInt32(bitPattern: innerColor))
                }
            }
        }
        
        let emoji = ChatTextInputTextCustomEmojiAttribute(
            interactivelySelectedFromPackId: nil,
            fileId: file?.fileId.id ?? 0,
            file: file
        )
        self.animationLayer = InlineStickerItemLayer(
            context: .account(context),
            userLocation: .other,
            attemptSynchronousLoad: false,
            emoji: emoji,
            file: file,
            cache: context.animationCache,
            renderer: context.animationRenderer,
            unique: true,
            placeholderColor: UIColor.white.withAlphaComponent(0.2),
            pointSize: CGSize(width: size.width * 2.0, height: size.height * 2.0),
            loopCount: 1
        )
        
        self.shadowLayer.contents = shadowImage?.cgImage
        self.shadowLayer.layerTintColor = color.cgColor
        self.shadowLayer.opacity = glowing ? 1.0 : 0.0
        
        super.init()
        
        let side = floor(size.width * 1.25)
        let starsFrame = CGSize(width: side, height: side).centered(in: CGRect(origin: .zero, size: size))
        self.starsLayer.frame = starsFrame
        self.starsLayer.update(color: glowing ? .white : color, size: starsFrame.size)
        
        self.addSublayer(self.shadowLayer)
        self.addSublayer(self.starsLayer)
        self.addSublayer(self.animationLayer)
        self.vgSetupSphere(color: color)
    }
    
    required init?(coder: NSCoder) {
        preconditionFailure()
    }
    
    override func layoutSublayers() {
        let vgSphereSide = floor(self.bounds.width * self.vgShellScale)
        let vgSphereFrame = CGRect(x: (self.bounds.width - vgSphereSide) / 2.0, y: (self.bounds.height - vgSphereSide) / 2.0, width: vgSphereSide, height: vgSphereSide)
        self.vgSphereBackLayer.frame = vgSphereFrame
        self.vgSphereFrontLayer.frame = vgSphereFrame
        self.shadowLayer.frame = CGRect(origin: .zero, size: self.bounds.size).insetBy(dx: -8.0, dy: -8.0)
        self.animationLayer.bounds = CGRect(origin: .zero, size: self.bounds.size)
        self.animationLayer.position = CGPoint(x: self.bounds.width / 2.0, y: self.bounds.height / 2.0)
    }
    
    // MARK: VGRAM — one dance step: a hop, a sway and a turn, scaled by the music's loudness
    func vgDance(level: CGFloat, time: CGFloat, index: Int, spin: CGFloat) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if level <= 0.001 {
            CATransaction.setDisableActions(false)
            CATransaction.setAnimationDuration(0.4)
            self.sublayerTransform = CATransform3DIdentity
        } else {
            let phase = CGFloat(index) * 1.7
            let hop = -abs(sin(time * 7.0 + phase)) * 10.0 * level
            let sway = sin(time * 4.0 + phase) * 0.35 * level
            let scale = 1.0 + 0.22 * level
            var transform = CATransform3DMakeTranslation(sin(time * 3.0 + phase) * 4.0 * level, hop, 0.0)
            transform = CATransform3DRotate(transform, sway + spin, 0.0, 0.0, 1.0)
            transform = CATransform3DScale(transform, scale, scale, 1.0)
            self.sublayerTransform = transform
        }
        CATransaction.commit()
    }

    func updateRotation(_ angle: CGFloat, transition: ComponentTransition) {
        self.animationLayer.transform = CATransform3DMakeRotation(angle, 0.0, 0.0, 1.0)
    }
    
    func startAnimations(index: Int) {
        let beginTime = Double(index) * 1.5
        
        if self.animation(forKey: "hover") == nil {
            let upDistance = CGFloat.random(in: 1.0 ..< 2.0)
            let downDistance = CGFloat.random(in: 1.0 ..< 2.0)
            let hoverDuration = TimeInterval.random(in: 3.5 ..< 4.5)
            
            let hoverAnimation = CABasicAnimation(keyPath: "transform.translation.y")
            hoverAnimation.duration = hoverDuration
            hoverAnimation.fromValue = -upDistance
            hoverAnimation.toValue = downDistance
            hoverAnimation.autoreverses = true
            hoverAnimation.repeatCount = .infinity
            hoverAnimation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            hoverAnimation.beginTime = beginTime
            hoverAnimation.isAdditive = true
            self.add(hoverAnimation, forKey: "hover")
        }
        
        if self.animationLayer.animation(forKey: "wiggle") == nil {
            let fromRotationAngle = CGFloat.random(in: 0.025 ..< 0.05)
            let toRotationAngle = CGFloat.random(in: 0.025 ..< 0.05)
            let wiggleDuration = TimeInterval.random(in: 2.0 ..< 3.0)
            
            let wiggleAnimation = CABasicAnimation(keyPath: "transform.rotation.z")
            wiggleAnimation.duration = wiggleDuration
            wiggleAnimation.fromValue = -fromRotationAngle
            wiggleAnimation.toValue = toRotationAngle
            wiggleAnimation.autoreverses = true
            wiggleAnimation.repeatCount = .infinity
            wiggleAnimation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            wiggleAnimation.beginTime = beginTime
            wiggleAnimation.isAdditive = true
            self.animationLayer.add(wiggleAnimation, forKey: "wiggle")
        }
        
        if self.shadowLayer.animation(forKey: "glow") == nil {
            let glowDuration = TimeInterval.random(in: 2.0 ..< 3.0)
            
            let glowAnimation = CABasicAnimation(keyPath: "transform.scale")
            glowAnimation.duration = glowDuration
            glowAnimation.fromValue = 1.0
            glowAnimation.toValue = 1.2
            glowAnimation.autoreverses = true
            glowAnimation.repeatCount = .infinity
            glowAnimation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            glowAnimation.beginTime = beginTime
            self.shadowLayer.add(glowAnimation, forKey: "glow")
        }
    }
}

private struct PositionGenerator {
    struct Position {
        let distance: CGFloat
        let angle: CGFloat
        let scale: CGFloat
        
        var relativeCartesian: CGPoint {
            return CGPoint(
                x: self.distance * cos(self.angle),
                y: self.distance * sin(self.angle)
            )
        }
    }
    
    let containerSize: CGSize
    let centerFrame: CGRect
    let exclusionZones: [CGRect]
    let minimumDistance: CGFloat
    let edgePadding: CGFloat
    let scaleRange: (min: CGFloat, max: CGFloat)
    
    let innerOrbitRange: (min: CGFloat, max: CGFloat)
    let outerOrbitRange: (min: CGFloat, max: CGFloat)
    let innerOrbitCount: Int
    
    private let lokiRng: LokiRng
    
    init(
        containerSize: CGSize,
        centerFrame: CGRect,
        exclusionZones: [CGRect],
        minimumDistance: CGFloat,
        edgePadding: CGFloat,
        seed: UInt,
        scaleRange: (min: CGFloat, max: CGFloat) = (0.7, 1.15),
        innerOrbitRange: (min: CGFloat, max: CGFloat) = (1.4, 2.2),
        outerOrbitRange: (min: CGFloat, max: CGFloat) = (2.5, 3.6),
        innerOrbitCount: Int = 4
    ) {
        self.containerSize = containerSize
        self.centerFrame = centerFrame
        self.exclusionZones = exclusionZones
        self.minimumDistance = minimumDistance
        self.edgePadding = edgePadding
        self.scaleRange = scaleRange
        self.innerOrbitRange = innerOrbitRange
        self.outerOrbitRange = outerOrbitRange
        self.innerOrbitCount = innerOrbitCount
        self.lokiRng = LokiRng(seed0: seed, seed1: 0, seed2: 0)
    }
    
    func generatePositions(count: Int, itemSize: CGSize) -> [Position] {
        var positions: [Position] = []
        
        let centerPoint = CGPoint(x: self.centerFrame.midX, y: self.centerFrame.midY)
        let centerRadius = min(self.centerFrame.width, self.centerFrame.height) / 2.0
        
        let maxAttempts = count * 200
        var attempts = 0
        
        var leftPositions = 0
        var rightPositions = 0
        
        let innerCount = min(self.innerOrbitCount, count)
        
        while positions.count < innerCount && attempts < maxAttempts {
            attempts += 1
            
            let placeOnLeftSide = rightPositions > leftPositions
            
            let orbitRangeSize = self.innerOrbitRange.max - self.innerOrbitRange.min
            let orbitDistanceFactor = self.innerOrbitRange.min + orbitRangeSize * CGFloat(self.lokiRng.next())
            let distance = orbitDistanceFactor * centerRadius
            
            let angleRange: CGFloat = placeOnLeftSide ? .pi : .pi
            let angleOffset: CGFloat = placeOnLeftSide ? .pi/2 : -(.pi/2)
            let angle = angleOffset + angleRange * CGFloat(self.lokiRng.next())
            
            let absolutePosition = getAbsolutePosition(distance: distance, angle: angle, centerPoint: centerPoint)
            
            if absolutePosition.x - itemSize.width/2 < self.edgePadding ||
                absolutePosition.x + itemSize.width/2 > self.containerSize.width - self.edgePadding ||
                absolutePosition.y - itemSize.height/2 < self.edgePadding ||
                absolutePosition.y + itemSize.height/2 > self.containerSize.height - self.edgePadding {
                continue
            }
            
            let itemRect = CGRect(
                x: absolutePosition.x - itemSize.width/2,
                y: absolutePosition.y - itemSize.height/2,
                width: itemSize.width,
                height: itemSize.height
            )
            
            if self.isValidPosition(itemRect, existingPositions: positions.map {
                getAbsolutePosition(distance: $0.distance, angle: $0.angle, centerPoint: centerPoint)
            }, itemSize: itemSize) {
                let scaleRangeSize = max(self.scaleRange.min + 0.1, 0.75) - self.scaleRange.max
                let scale = self.scaleRange.max + scaleRangeSize * CGFloat(self.lokiRng.next())
                positions.append(Position(distance: distance, angle: angle, scale: scale))
                
                if absolutePosition.x < centerPoint.x {
                    leftPositions += 1
                } else {
                    rightPositions += 1
                }
            }
        }
        
        let maxPossibleDistance = hypot(self.containerSize.width, self.containerSize.height) / 2
        
        while positions.count < count && attempts < maxAttempts {
            attempts += 1
            
            let placeOnLeftSide = rightPositions >= leftPositions
            
            let orbitRangeSize = self.outerOrbitRange.max - self.outerOrbitRange.min
            let orbitDistanceFactor = self.outerOrbitRange.min + orbitRangeSize * CGFloat(self.lokiRng.next())
            let distance = orbitDistanceFactor * centerRadius
            
            let angleRange: CGFloat = placeOnLeftSide ? .pi : .pi
            let angleOffset: CGFloat = placeOnLeftSide ? .pi/2 : -(.pi/2)
            let angle = angleOffset + angleRange * CGFloat(self.lokiRng.next())
            
            let absolutePosition = getAbsolutePosition(distance: distance, angle: angle, centerPoint: centerPoint)
            if absolutePosition.x - itemSize.width/2 < self.edgePadding ||
                absolutePosition.x + itemSize.width/2 > self.containerSize.width - self.edgePadding ||
                absolutePosition.y - itemSize.height/2 < self.edgePadding ||
                absolutePosition.y + itemSize.height/2 > self.containerSize.height - self.edgePadding {
                continue
            }
            
            let itemRect = CGRect(
                x: absolutePosition.x - itemSize.width/2,
                y: absolutePosition.y - itemSize.height/2,
                width: itemSize.width,
                height: itemSize.height
            )
            
            if self.isValidPosition(itemRect, existingPositions: positions.map {
                getAbsolutePosition(distance: $0.distance, angle: $0.angle, centerPoint: centerPoint)
            }, itemSize: itemSize) {
                let normalizedDistance = min(distance / maxPossibleDistance, 1.0)
                let scale = self.scaleRange.max - normalizedDistance * (self.scaleRange.max - self.scaleRange.min)
                positions.append(Position(distance: distance, angle: angle, scale: scale))
                
                if absolutePosition.x < centerPoint.x {
                    leftPositions += 1
                } else {
                    rightPositions += 1
                }
            }
        }
        
        return positions
    }
    
    func getAbsolutePosition(distance: CGFloat, angle: CGFloat, centerPoint: CGPoint) -> CGPoint {
        return CGPoint(
            x: centerPoint.x + distance * cos(angle),
            y: centerPoint.y + distance * sin(angle)
        )
    }
    
    private func isValidPosition(_ rect: CGRect, existingPositions: [CGPoint], itemSize: CGSize) -> Bool {
        if rect.minX < self.edgePadding || rect.maxX > self.containerSize.width - self.edgePadding ||
            rect.minY < self.edgePadding || rect.maxY > self.containerSize.height - self.edgePadding {
            return false
        }
        
        for zone in self.exclusionZones {
            if rect.intersects(zone) {
                return false
            }
        }
        
        let effectiveMinDistance = existingPositions.count > 5 ? max(self.minimumDistance * 0.7, 10.0) : self.minimumDistance
        
        for existingPosition in existingPositions {
            let distance = hypot(existingPosition.x - rect.midX, existingPosition.y - rect.midY)
            if distance < effectiveMinDistance {
                return false
            }
        }
        
        return true
    }
}

private func getAbsolutePosition(position: PositionGenerator.Position, centerPoint: CGPoint) -> CGPoint {
    return CGPoint(
        x: centerPoint.x + position.distance * cos(position.angle),
        y: centerPoint.y + position.distance * sin(position.angle)
    )
}

private func getAbsolutePosition(distance: CGFloat, angle: CGFloat, centerPoint: CGPoint) -> CGPoint {
    return CGPoint(
        x: centerPoint.x + distance * cos(angle),
        y: centerPoint.y + distance * sin(angle)
    )
}

private func windowFunction(t: CGFloat) -> CGFloat {
    return bezierPoint(0.6, 0.0, 0.4, 1.0, t)
}

private func patternScaleValueAt(fraction: CGFloat, t: CGFloat, reverse: Bool) -> CGFloat {
    let windowSize: CGFloat = 0.8

    let effectiveT: CGFloat
    let windowStartOffset: CGFloat
    let windowEndOffset: CGFloat
    if reverse {
        effectiveT = 1.0 - t
        windowStartOffset = 1.0
        windowEndOffset = -windowSize
    } else {
        effectiveT = t
        windowStartOffset = -windowSize
        windowEndOffset = 1.0
    }

    let windowPosition = (1.0 - fraction) * windowStartOffset + fraction * windowEndOffset
    let windowT = max(0.0, min(windowSize, effectiveT - windowPosition)) / windowSize
    let localT = 1.0 - windowFunction(t: windowT)

    return localT
}

private final class GiftAccessibilityElement: UIAccessibilityElement {
    var activate: (() -> Bool)?
    
    override func accessibilityActivate() -> Bool {
        return self.activate?() ?? false
    }
}

// MARK: VGram — gifts in glass spheres on orbits (Profile → "Gifts orbit the avatar")
// MARK: VGram — one gift bubble's state for the little physics of the header
private final class VGBubbleBody {
    let sizeFactor: CGFloat
    let phase: CGFloat
    var home = CGPoint()
    var position = CGPoint()
    var velocity = CGPoint()
    var angle: CGFloat = 0.0
    var baseAngle: CGFloat = 0.0
    var spin: CGFloat = 0.0
    var radius: CGFloat = 24.0
    var isDragging = false
    var order = 0
    var isPlaced = false
    var isActive = false

    init(sizeFactor: CGFloat, phase: CGFloat) {
        self.sizeFactor = sizeFactor
        self.phase = phase
    }
}

/// Bubbles of different sizes, as in the official app.
private let vgBubbleSizeFactors: [CGFloat] = [1.35, 0.9, 1.15, 0.8, 1.25, 1.0, 0.85, 1.2, 1.05, 0.9, 1.1, 0.95]

/// The display link holds this, not the view, so the view can go away.
private final class VGDepthLinkTarget: NSObject {
    private weak var view: PeerInfoGiftsCoverComponent.View?

    init(_ view: PeerInfoGiftsCoverComponent.View) {
        self.view = view
    }

    @objc func step() {
        if let view = self.view {
            view.vgDepthStep()
        }
    }
}

private final class VGDisplayLinkTarget: NSObject {
    private weak var view: PeerInfoGiftsCoverComponent.View?

    init(_ view: PeerInfoGiftsCoverComponent.View) {
        self.view = view
    }

    @objc func step(_ link: CADisplayLink) {
        if let view = self.view {
            view.vgStep(link)
        } else {
            link.invalidate()
        }
    }
}

/// Set while the Settings header builds its gift layers (item 302), read by the layers as they are made.
private var vgGiftForceGlass = false

func vgGiftOrbitsEnabled() -> Bool {
    return (UserDefaults.standard.object(forKey: "vadogram.giftOrbits") as? Bool) ?? true
}

private var vgGlassSphereCache: [String: (back: UIImage?, front: UIImage?)] = [:]

private func vgGlassSphereImages(side: CGFloat, tint: UIColor) -> (back: UIImage?, front: UIImage?) {
    var r: CGFloat = 1.0, g: CGFloat = 1.0, b: CGFloat = 1.0, a: CGFloat = 1.0
    tint.getRed(&r, green: &g, blue: &b, alpha: &a)
    let key = "\(Int(side)):\(Int(r * 255.0)):\(Int(g * 255.0)):\(Int(b * 255.0))"
    if let cached = vgGlassSphereCache[key] {
        return cached
    }
    let size = CGSize(width: side, height: side)
    let rect = CGRect(origin: .zero, size: size)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    // Body: almost clear in the middle, the backdrop colour and white gathering at the rim, darker at the bottom.
    let back = generateImage(size, rotatedContext: { size, context in
        context.clear(rect)
        context.addEllipse(in: rect)
        context.clip()
        let colors = [
            UIColor(red: r, green: g, blue: b, alpha: 0.16).cgColor,
            UIColor(red: r, green: g, blue: b, alpha: 0.24).cgColor,
            UIColor(white: 1.0, alpha: 0.30).cgColor
        ] as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: [0.0, 0.72, 1.0]) {
            let center = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
            context.drawRadialGradient(gradient, startCenter: center, startRadius: 0.0, endCenter: center, endRadius: size.width / 2.0, options: [])
        }
        let shade = [UIColor(white: 0.0, alpha: 0.0).cgColor, UIColor(white: 0.0, alpha: 0.16).cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: shade, locations: [0.55, 1.0]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: 0.0, y: 0.0), end: CGPoint(x: 0.0, y: size.height), options: [])
        }
    })
    // Shine: a soft highlight top left, a small bounce light bottom right and a thin rim.
    let front = generateImage(size, rotatedContext: { size, context in
        context.clear(rect)
        let highlightRect = CGRect(x: size.width * 0.17, y: size.height * 0.10, width: size.width * 0.42, height: size.height * 0.28)
        context.saveGState()
        context.addEllipse(in: highlightRect)
        context.clip()
        let highlight = [UIColor(white: 1.0, alpha: 0.85).cgColor, UIColor(white: 1.0, alpha: 0.0).cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: highlight, locations: [0.0, 1.0]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: highlightRect.minX, y: highlightRect.minY), end: CGPoint(x: highlightRect.minX, y: highlightRect.maxY), options: [])
        }
        context.restoreGState()
        let bounceRect = CGRect(x: size.width * 0.62, y: size.height * 0.70, width: size.width * 0.16, height: size.height * 0.09)
        context.setFillColor(UIColor(white: 1.0, alpha: 0.35).cgColor)
        context.fillEllipse(in: bounceRect)
        context.setStrokeColor(UIColor(white: 1.0, alpha: 0.5).cgColor)
        context.setLineWidth(1.0)
        context.strokeEllipse(in: rect.insetBy(dx: 0.75, dy: 0.75))
        // MARK: VGram — a soap-film shimmer along the rim: pink at the top right, blue at the bottom left
        context.saveGState()
        context.setLineWidth(max(1.5, size.width * 0.035))
        context.addEllipse(in: rect.insetBy(dx: size.width * 0.03, dy: size.width * 0.03))
        context.replacePathWithStrokedPath()
        context.clip()
        let film = [UIColor(red: 1.0, green: 0.55, blue: 0.85, alpha: 0.45).cgColor, UIColor(white: 1.0, alpha: 0.05).cgColor, UIColor(red: 0.45, green: 0.75, blue: 1.0, alpha: 0.45).cgColor] as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: film, locations: [0.0, 0.5, 1.0]) {
            context.drawLinearGradient(gradient, start: CGPoint(x: size.width, y: 0.0), end: CGPoint(x: 0.0, y: size.height), options: [])
        }
        context.restoreGState()
    })
    let result = (back: back, front: front)
    vgGlassSphereCache[key] = result
    return result
}

// MARK: VGram — gift shells (item 159): what the gifts in the profile header sit in instead of the glass bubble.
// Most of them let the gift's own colour flow out into the header, so neighbouring gifts blend into one gradient.
let vgGiftShellValues = ["glass", "aura", "flood", "halo", "neon", "nebula", "rays", "pedestal", "crystal", "frame", "bare"]

func vgGiftShell() -> String {
    let value = UserDefaults.standard.string(forKey: "vadogram.giftShell") ?? "glass"
    return vgGiftShellValues.contains(value) ? value : "glass"
}

/// The shell image's side next to the gift's side.
private func vgGiftShellScale(_ shell: String) -> CGFloat {
    switch shell {
    case "aura":
        return 3.2
    case "flood":
        return 6.0
    case "nebula":
        return 3.6
    case "rays":
        return 3.0
    case "halo", "neon":
        return 1.9
    case "pedestal":
        return 2.0
    case "crystal", "frame":
        return 1.45
    default:
        return 1.5
    }
}

private var vgGiftShellCache: [String: (back: UIImage?, front: UIImage?)] = [:]

private func vgGiftShellImages(shell: String, side: CGFloat, giftSide: CGFloat, tint: UIColor) -> (back: UIImage?, front: UIImage?) {
    var r: CGFloat = 1.0, g: CGFloat = 1.0, b: CGFloat = 1.0, a: CGFloat = 1.0
    tint.getRed(&r, green: &g, blue: &b, alpha: &a)
    let key = "\(shell):\(Int(side)):\(Int(r * 255.0)):\(Int(g * 255.0)):\(Int(b * 255.0))"
    if let cached = vgGiftShellCache[key] {
        return cached
    }
    let size = CGSize(width: side, height: side)
    let rect = CGRect(origin: .zero, size: size)
    let center = CGPoint(x: side / 2.0, y: side / 2.0)
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    func color(_ alpha: CGFloat) -> CGColor {
        return UIColor(red: r, green: g, blue: b, alpha: alpha).cgColor
    }
    func radial(_ context: CGContext, _ colors: [CGColor], _ locations: [CGFloat], radius: CGFloat, at point: CGPoint? = nil) {
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: locations) {
            let c = point ?? center
            context.drawRadialGradient(gradient, startCenter: c, startRadius: 0.0, endCenter: c, endRadius: radius, options: [])
        }
    }
    var back: UIImage?
    var front: UIImage?
    switch shell {
    case "aura":
        // Colour glow: a soft cloud of the gift's colour that fades out well past the gift.
        back = generateImage(size, rotatedContext: { _, context in
            context.clear(rect)
            radial(context, [color(0.55), color(0.28), color(0.0)], [0.0, 0.45, 1.0], radius: side / 2.0)
        })
    case "flood":
        // Colour flood: a very wide, faint wash, so the colours of all gifts run to the edges of the header and mix.
        back = generateImage(size, rotatedContext: { _, context in
            context.clear(rect)
            radial(context, [color(0.42), color(0.22), color(0.08), color(0.0)], [0.0, 0.25, 0.6, 1.0], radius: side / 2.0)
        })
    case "halo":
        // Halo: a thin bright ring of the gift's colour with a little glow on both sides.
        back = generateImage(size, rotatedContext: { _, context in
            context.clear(rect)
            radial(context, [color(0.0), color(0.0), color(0.35), color(0.9), color(0.35), color(0.0)], [0.0, 0.62, 0.74, 0.8, 0.86, 1.0], radius: side / 2.0)
        })
    case "neon":
        // Neon: a coloured tube with a white core and a strong glow around it.
        back = generateImage(size, rotatedContext: { _, context in
            context.clear(rect)
            radial(context, [color(0.0), color(0.0), color(0.5), color(0.0)], [0.0, 0.55, 0.78, 1.0], radius: side / 2.0)
            let ringRect = rect.insetBy(dx: side * 0.13, dy: side * 0.13)
            context.setShadow(offset: .zero, blur: side * 0.08, color: color(1.0))
            context.setStrokeColor(color(1.0))
            context.setLineWidth(max(2.0, side * 0.035))
            context.strokeEllipse(in: ringRect)
            context.setShadow(offset: .zero, blur: 0.0, color: nil)
            context.setStrokeColor(UIColor(white: 1.0, alpha: 0.9).cgColor)
            context.setLineWidth(max(1.0, side * 0.012))
            context.strokeEllipse(in: ringRect)
        })
    case "nebula":
        // Nebula: three soft clouds of the gift's colour, a lighter and a deeper shade, drifting off-centre.
        back = generateImage(size, rotatedContext: { _, context in
            context.clear(rect)
            radial(context, [color(0.45), color(0.0)], [0.0, 1.0], radius: side * 0.34, at: CGPoint(x: side * 0.4, y: side * 0.42))
            radial(context, [UIColor(red: min(1.0, r + 0.25), green: min(1.0, g + 0.25), blue: min(1.0, b + 0.25), alpha: 0.4).cgColor, UIColor(red: r, green: g, blue: b, alpha: 0.0).cgColor], [0.0, 1.0], radius: side * 0.3, at: CGPoint(x: side * 0.62, y: side * 0.55))
            radial(context, [UIColor(red: r * 0.7, green: g * 0.7, blue: b * 0.7, alpha: 0.35).cgColor, UIColor(red: r, green: g, blue: b, alpha: 0.0).cgColor], [0.0, 1.0], radius: side * 0.28, at: CGPoint(x: side * 0.48, y: side * 0.66))
        })
    case "rays":
        // Rays: a sunburst of the gift's colour fading out from the middle.
        back = generateImage(size, rotatedContext: { _, context in
            context.clear(rect)
            context.saveGState()
            let count = 12
            for i in 0 ..< count {
                let angle = CGFloat(i) / CGFloat(count) * 2.0 * CGFloat.pi
                let spread = CGFloat.pi / CGFloat(count) * 0.55
                context.move(to: center)
                context.addLine(to: CGPoint(x: center.x + cos(angle - spread) * side, y: center.y + sin(angle - spread) * side))
                context.addLine(to: CGPoint(x: center.x + cos(angle + spread) * side, y: center.y + sin(angle + spread) * side))
                context.closePath()
            }
            context.clip()
            radial(context, [color(0.55), color(0.18), color(0.0)], [0.0, 0.5, 1.0], radius: side / 2.0)
            context.restoreGState()
            radial(context, [color(0.35), color(0.0)], [0.0, 1.0], radius: side * 0.25)
        })
    case "pedestal":
        // Pedestal: the gift stands on a glowing disc of its colour, lit from below.
        back = generateImage(size, rotatedContext: { _, context in
            context.clear(rect)
            radial(context, [color(0.3), color(0.0)], [0.0, 1.0], radius: side * 0.45, at: CGPoint(x: center.x, y: side * 0.62))
            let disc = CGRect(x: side * 0.2, y: side * 0.7, width: side * 0.6, height: side * 0.12)
            context.saveGState()
            context.addEllipse(in: disc)
            context.clip()
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: [UIColor(white: 1.0, alpha: 0.85).cgColor, color(0.85)] as CFArray, locations: [0.0, 1.0]) {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0.0, y: disc.minY), end: CGPoint(x: 0.0, y: disc.maxY), options: [])
            }
            context.restoreGState()
        })
    case "crystal":
        // Crystal: a faceted hexagon of tinted glass with light edges.
        let hexagon = CGMutablePath()
        for i in 0 ..< 6 {
            let angle = CGFloat(i) / 6.0 * 2.0 * CGFloat.pi - CGFloat.pi / 2.0
            let point = CGPoint(x: center.x + cos(angle) * side * 0.48, y: center.y + sin(angle) * side * 0.48)
            if i == 0 {
                hexagon.move(to: point)
            } else {
                hexagon.addLine(to: point)
            }
        }
        hexagon.closeSubpath()
        back = generateImage(size, rotatedContext: { _, context in
            context.clear(rect)
            context.addPath(hexagon)
            context.clip()
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: [color(0.38), color(0.12), color(0.3)] as CFArray, locations: [0.0, 0.5, 1.0]) {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0.0, y: 0.0), end: CGPoint(x: side, y: side), options: [])
            }
        })
        front = generateImage(size, rotatedContext: { _, context in
            context.clear(rect)
            context.addPath(hexagon)
            context.setStrokeColor(UIColor(white: 1.0, alpha: 0.75).cgColor)
            context.setLineWidth(1.2)
            context.strokePath()
            context.setStrokeColor(UIColor(white: 1.0, alpha: 0.3).cgColor)
            context.setLineWidth(0.8)
            context.move(to: CGPoint(x: center.x, y: center.y - side * 0.48))
            context.addLine(to: center)
            context.addLine(to: CGPoint(x: center.x - side * 0.415, y: center.y + side * 0.24))
            context.move(to: center)
            context.addLine(to: CGPoint(x: center.x + side * 0.415, y: center.y + side * 0.24))
            context.strokePath()
        })
    case "frame":
        // Frame: a rounded tile filled with a gradient of the gift's colour, like a collectible card.
        back = generateImage(size, rotatedContext: { _, context in
            context.clear(rect)
            let tile = UIBezierPath(roundedRect: rect.insetBy(dx: side * 0.04, dy: side * 0.04), cornerRadius: side * 0.24).cgPath
            context.addPath(tile)
            context.clip()
            if let gradient = CGGradient(colorsSpace: colorSpace, colors: [UIColor(red: min(1.0, r + 0.2), green: min(1.0, g + 0.2), blue: min(1.0, b + 0.2), alpha: 0.9).cgColor, color(0.95)] as CFArray, locations: [0.0, 1.0]) {
                context.drawLinearGradient(gradient, start: CGPoint(x: 0.0, y: 0.0), end: CGPoint(x: 0.0, y: side), options: [])
            }
        })
        front = generateImage(size, rotatedContext: { _, context in
            context.clear(rect)
            let tile = UIBezierPath(roundedRect: rect.insetBy(dx: side * 0.04, dy: side * 0.04), cornerRadius: side * 0.24).cgPath
            context.addPath(tile)
            context.setStrokeColor(UIColor(white: 1.0, alpha: 0.6).cgColor)
            context.setLineWidth(1.0)
            context.strokePath()
        })
    default:
        // Bare: no shell at all, only a soft coloured shadow under the gift.
        back = generateImage(size, rotatedContext: { _, context in
            context.clear(rect)
            radial(context, [color(0.3), color(0.0)], [0.0, 1.0], radius: side * 0.42, at: CGPoint(x: center.x, y: side * 0.56))
        })
    }
    let result = (back: back, front: front)
    vgGiftShellCache[key] = result
    return result
}
