import Foundation
import UIKit
import Display

final class AyuTranscriptionReveal {
    private var container: CALayer?
    private weak var hiddenLayer: CALayer?
    private var token: Int = 0
    private(set) var size: CGSize?

    static let maxDuration: Double = 0.75
    static let rise: CGFloat = 10.0

    static func duration(characters: Int) -> Double {
        return min(maxDuration, 0.3 + 0.0025 * Double(characters))
    }

    static func commonPrefixLength(_ lhs: String, _ rhs: String) -> Int {
        let a = Array(lhs.utf16)
        let b = Array(rhs.utf16)
        var i = 0
        while i < a.count && i < b.count && a[i] == b[i] {
            i += 1
        }
        return i
    }

    func cancel() {
        self.token += 1
        self.container?.removeFromSuperlayer()
        self.container = nil
        self.hiddenLayer?.opacity = 1.0
        self.hiddenLayer = nil
        self.size = nil
    }

    func run(textLayer: CALayer, in superlayer: CALayer, layout: TextNodeLayout, string: String, from start: Int) -> Bool {
        self.cancel()

        let size = textLayer.bounds.size
        guard let contents = textLayer.contents, size.width > 0.0, size.height > 0.0 else {
            return false
        }

        let ns = string as NSString
        let length = ns.length
        guard length > 0 else {
            return false
        }
        var location = max(0, min(start, length))
        if location < length {
            location = ns.rangeOfComposedCharacterSequence(at: location).location
        }
        guard location < length else {
            return false
        }

        var units: [CGRect] = []
        var characters = 0
        var index = location
        while index < length {
            let range = ns.rangeOfComposedCharacterSequence(at: index)
            index = range.location + range.length
            characters += 1
            if ns.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                continue
            }
            if let rect = layout.rangeRects(in: range)?.rects.first, rect.width > 0.0, rect.height > 0.0 {
                units.append(rect)
            }
        }
        guard !units.isEmpty else {
            return false
        }

        let limit = 400
        if units.count > limit {
            let chunk = Int(ceil(Double(units.count) / Double(limit)))
            var merged: [CGRect] = []
            var current: CGRect?
            var count = 0
            for rect in units {
                if let value = current, count < chunk, abs(value.minY - rect.minY) < 0.5 {
                    current = value.union(rect)
                    count += 1
                } else {
                    if let value = current {
                        merged.append(value)
                    }
                    current = rect
                    count = 1
                }
            }
            if let value = current {
                merged.append(value)
            }
            units = merged
        }

        let container = CALayer()
        container.frame = textLayer.frame
        superlayer.insertSublayer(container, above: textLayer)

        func makeSlice(_ rect: CGRect) -> CALayer {
            let slice = CALayer()
            slice.contents = contents
            slice.contentsScale = textLayer.contentsScale
            slice.contentsGravity = .resize
            slice.contentsRect = CGRect(x: rect.minX / size.width, y: rect.minY / size.height, width: rect.width / size.width, height: rect.height / size.height)
            slice.frame = rect
            container.addSublayer(slice)
            return slice
        }

        if location > 0, let rects = layout.rangeRects(in: NSRange(location: 0, length: location))?.rects {
            for rect in rects where rect.width > 0.0 && rect.height > 0.0 {
                let _ = makeSlice(rect)
            }
        }

        let duration = AyuTranscriptionReveal.duration(characters: characters)
        let unitDuration = duration * 0.4
        let stagger = units.count > 1 ? (duration - unitDuration) / Double(units.count - 1) : 0.0
        let timing = CAMediaTimingFunction(controlPoints: 0.22, 1.0, 0.36, 1.0)
        let now = container.convertTime(CACurrentMediaTime(), from: nil)

        for (i, rect) in units.enumerated() {
            let slice = makeSlice(rect)

            let opacity = CABasicAnimation(keyPath: "opacity")
            opacity.fromValue = 0.0 as NSNumber
            opacity.toValue = 1.0 as NSNumber
            opacity.fillMode = .both

            let translation = CABasicAnimation(keyPath: "transform.translation.y")
            translation.fromValue = AyuTranscriptionReveal.rise as NSNumber
            translation.toValue = 0.0 as NSNumber
            translation.fillMode = .both

            let group = CAAnimationGroup()
            group.animations = [opacity, translation]
            group.duration = unitDuration
            group.beginTime = now + Double(i) * stagger
            group.fillMode = .backwards
            group.timingFunction = timing
            group.isRemovedOnCompletion = true
            slice.add(group, forKey: "ayuReveal")
        }

        textLayer.opacity = 0.0
        self.container = container
        self.hiddenLayer = textLayer
        self.size = size

        let token = self.token
        DispatchQueue.main.asyncAfter(deadline: .now() + duration + 0.05) { [weak self] in
            guard let self, self.token == token else {
                return
            }
            self.cancel()
        }
        return true
    }
}
