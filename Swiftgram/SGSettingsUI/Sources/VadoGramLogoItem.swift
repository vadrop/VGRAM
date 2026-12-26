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
        .joined(separator: "  ·  ")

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
        return UIGraphicsImageRenderer(size: size).image { _ in
            let bounds = CGRect(origin: .zero, size: size)
            UIColor(rgb: dark ? 0x1c1c1e : 0xffffff).setFill()
            UIBezierPath(roundedRect: bounds, cornerRadius: 22).fill()
            let primary = UIColor(white: dark ? 1 : 0, alpha: 1)
            let side: CGFloat = 46
            let icon = CGRect(x: 16, y: (size.height - side) / 2, width: side, height: side)
            if let logo = UIImage(named: "VGQuartz") ?? UIImage(bundleImageName: "SwiftgramSettings") {
                let context = UIGraphicsGetCurrentContext()
                context?.saveGState()
                UIBezierPath(roundedRect: icon, cornerRadius: 11).addClip()
                logo.draw(in: icon)
                context?.restoreGState()
            }
            ("VGRAM" as NSString).draw(at: CGPoint(x: 76, y: 16), withAttributes: [
                .font: UIFont.systemFont(ofSize: 19, weight: .semibold), .foregroundColor: primary
            ])
            (self.version as NSString).draw(at: CGPoint(x: 76, y: 42), withAttributes: [
                .font: UIFont.systemFont(ofSize: 14), .foregroundColor: primary.withAlphaComponent(0.60)
            ])
        }
    }

    func asyncLayout() -> (_ item: VadoGramLogoItem, _ params: ListViewItemLayoutParams) -> (ListViewItemNodeLayout, () -> Void) {
        return { [weak self] item, params in
            let left = max(12.0, params.leftInset)
            let right = max(12.0, params.rightInset)
            let frame = CGRect(x: left, y: 10.0, width: max(1.0, params.width - left - right), height: 78.0)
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
