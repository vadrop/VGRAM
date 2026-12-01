// MARK: VGram — the large VGram wordmark at the top of the VGram settings (laid out like AorusGram's menu).
import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import ItemListUI
import AppBundle

final class VadoGramLogoItem: ListViewItem, ItemListItem {
    let color: UIColor
    let sectionId: ItemListSectionId
    let isAlwaysPlain: Bool = true

    init(color: UIColor, sectionId: ItemListSectionId) {
        self.color = color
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
    private var currentColor: UIColor?

    var tag: ItemListItemTag? {
        return nil
    }

    init() {
        self.imageNode = ASImageNode()
        self.imageNode.isLayerBacked = true
        self.imageNode.displaysAsynchronously = false
        self.imageNode.displayWithoutProcessing = true
        super.init(layerBacked: false)
        self.addSubnode(self.imageNode)
    }

    func asyncLayout() -> (_ item: VadoGramLogoItem, _ params: ListViewItemLayoutParams) -> (ListViewItemNodeLayout, () -> Void) {
        return { item, params in
            let height: CGFloat = 104.0
            let layout = ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: height), insets: UIEdgeInsets())
            return (layout, { [weak self] in
                guard let self else {
                    return
                }
                if self.currentColor != item.color || self.imageNode.image == nil {
                    self.currentColor = item.color
                    if let image = UIImage(bundleImageName: "VGramWordmark") {
                        self.imageNode.image = generateTintedImage(image: image, color: item.color)
                    }
                }
                if let image = self.imageNode.image {
                    let maxWidth = min(params.width - params.leftInset - params.rightInset - 80.0, 260.0)
                    let scale = min(1.0, maxWidth / max(1.0, image.size.width))
                    let size = CGSize(width: floor(image.size.width * scale), height: floor(image.size.height * scale))
                    self.imageNode.frame = CGRect(origin: CGPoint(x: floor((params.width - size.width) / 2.0), y: floor((height - size.height) / 2.0)), size: size)
                }
            })
        }
    }
}
