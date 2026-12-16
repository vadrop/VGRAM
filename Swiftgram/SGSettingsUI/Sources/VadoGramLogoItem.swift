// VGRAM settings masthead, rendered at the actual list width.
import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import ItemListUI
import AppBundle

final class VadoGramLogoItem: ListViewItem, ItemListItem {
    let dark: Bool
    let sectionId: ItemListSectionId
    let isAlwaysPlain: Bool = true

    init(dark: Bool, sectionId: ItemListSectionId) {
        self.dark = dark
        self.sectionId = sectionId
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        async {
            let node = VadoGramLogoItemNode()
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

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let nodeValue = node() as? VadoGramLogoItemNode else {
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

final class VadoGramLogoItemNode: ListViewItemNode, ItemListItemNode {
    private let imageNode: ASImageNode
    private var currentDark: Bool?
    private let version = ["CFBundleShortVersionString", "CFBundleVersion"]
        .compactMap { Bundle.main.object(forInfoDictionaryKey: $0) as? String }
        .joined(separator: "   /   ")

    var tag: ItemListItemTag? {
        return nil
    }

    init() {
        self.imageNode = ASImageNode()
        self.imageNode.isLayerBacked = false
        self.imageNode.displaysAsynchronously = false
        self.imageNode.displayWithoutProcessing = true
        super.init(layerBacked: false)
        self.addSubnode(self.imageNode)
    }

    private func banner(size: CGSize, dark: Bool) -> UIImage {
        return UIGraphicsImageRenderer(size: size).image { renderer in
            let bounds = CGRect(origin: .zero, size: size)
            UIBezierPath(roundedRect: bounds, cornerRadius: 22.0).addClip()
            UIColor(white: dark ? 0.12 : 0.065, alpha: 1.0).setFill()
            renderer.fill(bounds)
            let context = renderer.cgContext
            let stops = [UIColor(red: 0.32, green: 0.33, blue: 0.46, alpha: 1).cgColor, UIColor.clear.cgColor]
            if let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: stops as CFArray, locations: nil) {
                let center = CGPoint(x: size.width * 0.83, y: 0.0)
                context.drawRadialGradient(glow, startCenter: center, startRadius: 0, endCenter: center, endRadius: size.width * 0.54, options: [])
            }

            // A fan of fine curves, confined to the right of the wordmark.
            let span = size.width * 0.53
            for index in 0 ... 36 {
                let t = CGFloat(index) / 36.0
                let line = UIBezierPath()
                line.move(to: CGPoint(x: size.width - span, y: size.height + 8.0))
                line.addCurve(to: CGPoint(x: size.width + 4.0, y: 84.0 - 116.0 * t),
                              controlPoint1: CGPoint(x: size.width - span * 0.72, y: 85.0 - 195.0 * t),
                              controlPoint2: CGPoint(x: size.width - span * 0.30, y: 151.0 * t - 22.0))
                UIColor(white: 1.0, alpha: 0.22 + 0.45 * t).setStroke()
                line.lineWidth = 0.65
                line.stroke()
            }

            let width = min(152.0, size.width * 0.40)
            if let source = UIImage(bundleImageName: "VGramWordmark"), let image = generateTintedImage(image: source, color: .white) {
                let scale = min(width / max(1.0, image.size.width), 34.0 / max(1.0, image.size.height))
                let height = image.size.height * scale
                image.draw(in: CGRect(x: 20.0, y: floor(36.0 - height / 2.0), width: image.size.width * scale, height: height))
            } else {
                ("VGRAM" as NSString).draw(at: CGPoint(x: 20.0, y: 19.0), withAttributes: [
                    .font: UIFont.systemFont(ofSize: 26.0, weight: .bold), .foregroundColor: UIColor.white
                ])
            }
            (self.version as NSString).draw(at: CGPoint(x: 21.0, y: 61.0), withAttributes: [
                .font: UIFont.monospacedDigitSystemFont(ofSize: 13.0, weight: .medium),
                .foregroundColor: UIColor(white: 0.84, alpha: 1.0)
            ])
        }
    }

    func asyncLayout() -> (_ item: VadoGramLogoItem, _ params: ListViewItemLayoutParams) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params in
            let left = max(12.0, params.leftInset)
            let right = max(12.0, params.rightInset)
            let frame = CGRect(x: left, y: 10.0, width: max(1.0, params.width - left - right), height: 96.0)
            let layout = ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: frame.maxY), insets: .zero)
            return (layout, {
                guard let self else { return }
                if self.currentDark != item.dark || self.imageNode.image?.size != frame.size {
                    self.currentDark = item.dark
                    self.imageNode.image = self.banner(size: frame.size, dark: item.dark)
                    self.imageNode.isAccessibilityElement = true
                    self.imageNode.accessibilityLabel = "VGRAM " + self.version
                }
                self.imageNode.frame = frame
            })
        }
    }
}
