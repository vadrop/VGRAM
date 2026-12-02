import Foundation
import UIKit

// MARK: VGram — effects around the avatar in profiles (besides the gifts in glass spheres). Picked in
// VGRAM → Appearance → Effects → «Эффект профиля». Particles are drawn by Core Animation, so the phone barely warms.
public let vgProfileEffectKey = "vadogram.profileEffect"
public let vgProfileEffectChangedNotification = Notification.Name("vadogram.profileEffectChanged")

final class VGProfileEffectView: UIView {
    private let emitter = CAEmitterLayer()
    private let auraLayer = CAShapeLayer()
    private var currentKind: String = ""
    private var currentCenter: CGPoint = .zero
    private var currentRadius: CGFloat = 0.0

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        self.clipsToBounds = false
        self.layer.addSublayer(self.auraLayer)
        self.layer.addSublayer(self.emitter)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    static func selectedKind() -> String {
        return UserDefaults.standard.string(forKey: vgProfileEffectKey) ?? "none"
    }

    func update(avatarCenter: CGPoint, avatarRadius: CGFloat, accent: UIColor) {
        let kind = VGProfileEffectView.selectedKind()
        self.isHidden = kind == "none"
        let moved = abs(avatarCenter.x - self.currentCenter.x) > 0.5 || abs(avatarCenter.y - self.currentCenter.y) > 0.5 || abs(avatarRadius - self.currentRadius) > 0.5
        self.currentCenter = avatarCenter
        self.currentRadius = avatarRadius
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.emitter.emitterPosition = avatarCenter
        self.emitter.frame = self.bounds
        self.auraLayer.frame = self.bounds
        CATransaction.commit()
        if kind == self.currentKind && !moved {
            return
        }
        if kind != self.currentKind {
            self.currentKind = kind
            self.setup(kind: kind, radius: avatarRadius, accent: accent)
        } else {
            self.updateGeometry(kind: kind, radius: avatarRadius)
        }
    }

    private func updateGeometry(kind: String, radius: CGFloat) {
        self.emitter.emitterSize = CGSize(width: radius * 2.4, height: radius * 2.4)
        if kind == "aura" {
            let rect = CGRect(x: self.currentCenter.x - radius * 1.12, y: self.currentCenter.y - radius * 1.12, width: radius * 2.24, height: radius * 2.24)
            self.auraLayer.path = UIBezierPath(ovalIn: rect).cgPath
        }
    }

    private static func dotImage(side: CGFloat, shape: String) -> CGImage? {
        let size = CGSize(width: side, height: side)
        let renderer = UIGraphicsImageRenderer(size: size)
        let image = renderer.image { context in
            let cg = context.cgContext
            cg.setFillColor(UIColor.white.cgColor)
            let rect = CGRect(origin: .zero, size: size)
            switch shape {
            case "star":
                let path = UIBezierPath()
                let center = CGPoint(x: side / 2.0, y: side / 2.0)
                for i in 0 ..< 8 {
                    let angle = CGFloat(i) * .pi / 4.0 - .pi / 2.0
                    let length = i % 2 == 0 ? side / 2.0 : side / 7.0
                    let point = CGPoint(x: center.x + cos(angle) * length, y: center.y + sin(angle) * length)
                    if i == 0 {
                        path.move(to: point)
                    } else {
                        path.addLine(to: point)
                    }
                }
                path.close()
                path.fill()
            case "heart":
                let w = side, h = side
                let path = UIBezierPath()
                path.move(to: CGPoint(x: w / 2.0, y: h * 0.9))
                path.addCurve(to: CGPoint(x: 0.0, y: h * 0.3), controlPoint1: CGPoint(x: w * 0.2, y: h * 0.7), controlPoint2: CGPoint(x: 0.0, y: h * 0.5))
                path.addArc(withCenter: CGPoint(x: w * 0.25, y: h * 0.3), radius: w * 0.25, startAngle: .pi, endAngle: 0.0, clockwise: true)
                path.addArc(withCenter: CGPoint(x: w * 0.75, y: h * 0.3), radius: w * 0.25, startAngle: .pi, endAngle: 0.0, clockwise: true)
                path.addCurve(to: CGPoint(x: w / 2.0, y: h * 0.9), controlPoint1: CGPoint(x: w, y: h * 0.5), controlPoint2: CGPoint(x: w * 0.8, y: h * 0.7))
                path.fill()
            case "ring":
                cg.setStrokeColor(UIColor.white.cgColor)
                cg.setLineWidth(max(1.0, side * 0.12))
                cg.strokeEllipse(in: rect.insetBy(dx: side * 0.1, dy: side * 0.1))
            default:
                let colors = [UIColor.white.cgColor, UIColor.white.withAlphaComponent(0.0).cgColor] as CFArray
                if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) {
                    cg.drawRadialGradient(gradient, startCenter: CGPoint(x: side / 2.0, y: side / 2.0), startRadius: 0.0, endCenter: CGPoint(x: side / 2.0, y: side / 2.0), endRadius: side / 2.0, options: [])
                }
            }
        }
        return image.cgImage
    }

    private func setup(kind: String, radius: CGFloat, accent: UIColor) {
        self.emitter.emitterCells = nil
        self.emitter.removeAllAnimations()
        self.auraLayer.removeAllAnimations()
        self.auraLayer.path = nil
        self.auraLayer.fillColor = nil
        self.auraLayer.strokeColor = nil
        self.emitter.birthRate = 1.0
        self.emitter.renderMode = .additive
        self.emitter.emitterShape = .circle
        self.emitter.emitterMode = .outline
        self.emitter.emitterSize = CGSize(width: radius * 2.4, height: radius * 2.4)

        let cell = CAEmitterCell()
        cell.color = accent.cgColor
        switch kind {
        case "stars":
            // Twinkling stars around the avatar
            cell.contents = VGProfileEffectView.dotImage(side: 18.0, shape: "star")
            cell.birthRate = 6.0
            cell.lifetime = 2.6
            cell.velocity = 6.0
            cell.velocityRange = 6.0
            cell.emissionRange = .pi * 2.0
            cell.scale = 0.6
            cell.scaleRange = 0.4
            cell.alphaSpeed = -0.35
            cell.spin = 0.6
            cell.spinRange = 1.2
            cell.color = UIColor.white.cgColor
            cell.redRange = 0.0
        case "sparkles":
            // Sparks flying outwards in the accent colour
            self.emitter.emitterMode = .outline
            cell.contents = VGProfileEffectView.dotImage(side: 10.0, shape: "dot")
            cell.birthRate = 30.0
            cell.lifetime = 1.6
            cell.velocity = 36.0
            cell.velocityRange = 20.0
            cell.emissionRange = .pi * 2.0
            cell.scale = 0.5
            cell.scaleRange = 0.3
            cell.alphaSpeed = -0.6
        case "bubbles":
            // Soap bubbles rising from behind the avatar
            self.emitter.renderMode = .unordered
            cell.contents = VGProfileEffectView.dotImage(side: 24.0, shape: "ring")
            cell.birthRate = 3.0
            cell.lifetime = 4.0
            cell.velocity = 22.0
            cell.velocityRange = 10.0
            cell.emissionLongitude = -.pi / 2.0
            cell.emissionRange = .pi / 3.0
            cell.yAcceleration = -6.0
            cell.scale = 0.7
            cell.scaleRange = 0.5
            cell.alphaSpeed = -0.2
            cell.color = UIColor.white.withAlphaComponent(0.8).cgColor
        case "hearts":
            // Hearts floating up
            self.emitter.renderMode = .unordered
            cell.contents = VGProfileEffectView.dotImage(side: 20.0, shape: "heart")
            cell.birthRate = 2.5
            cell.lifetime = 3.5
            cell.velocity = 26.0
            cell.velocityRange = 8.0
            cell.emissionLongitude = -.pi / 2.0
            cell.emissionRange = .pi / 4.0
            cell.scale = 0.7
            cell.scaleRange = 0.3
            cell.alphaSpeed = -0.25
            cell.spinRange = 0.6
            cell.color = UIColor(red: 1.0, green: 0.33, blue: 0.5, alpha: 1.0).cgColor
        case "orbit":
            // A ring of light dots circling the avatar
            self.emitter.emitterMode = .outline
            cell.contents = VGProfileEffectView.dotImage(side: 8.0, shape: "dot")
            cell.birthRate = 40.0
            cell.lifetime = 0.9
            cell.velocity = 0.0
            cell.scale = 0.6
            cell.alphaSpeed = -1.0
        case "aura":
            // A soft pulsing glow ring in the accent colour
            self.emitter.birthRate = 0.0
            let rect = CGRect(x: self.currentCenter.x - radius * 1.12, y: self.currentCenter.y - radius * 1.12, width: radius * 2.24, height: radius * 2.24)
            self.auraLayer.path = UIBezierPath(ovalIn: rect).cgPath
            self.auraLayer.fillColor = UIColor.clear.cgColor
            self.auraLayer.strokeColor = accent.cgColor
            self.auraLayer.lineWidth = 3.0
            self.auraLayer.shadowColor = accent.cgColor
            self.auraLayer.shadowRadius = 12.0
            self.auraLayer.shadowOpacity = 1.0
            self.auraLayer.shadowOffset = .zero
            let pulse = CABasicAnimation(keyPath: "opacity")
            pulse.fromValue = 0.35
            pulse.toValue = 1.0
            pulse.duration = 1.4
            pulse.autoreverses = true
            pulse.repeatCount = .infinity
            self.auraLayer.add(pulse, forKey: "vgPulse")
            return
        default:
            self.emitter.birthRate = 0.0
            return
        }
        self.emitter.emitterCells = [cell]
    }
}
