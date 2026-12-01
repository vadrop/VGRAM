// MARK: VGram — "Message screenshot" (idea from mad's Message Shot): draws one message as it looks in the chat onto
// a plain background and opens the share sheet, so it can be saved to Photos or sent anywhere.
import Foundation
import UIKit
import Display

func vgShareMessageShot(view: UIView, background: UIColor) {
    let bounds = view.bounds
    guard bounds.width > 1.0, bounds.height > 1.0 else {
        return
    }
    let padding: CGFloat = 16.0
    let size = CGSize(width: bounds.width + padding * 2.0, height: bounds.height + padding * 2.0)
    let format = UIGraphicsImageRendererFormat()
    format.scale = UIScreen.main.scale
    let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
        background.setFill()
        context.fill(CGRect(origin: .zero, size: size))
        view.drawHierarchy(in: CGRect(origin: CGPoint(x: padding, y: padding), size: bounds.size), afterScreenUpdates: false)
    }
    let activity = UIActivityViewController(activityItems: [image], applicationActivities: nil)
    if let top = vgTopViewController() {
        activity.popoverPresentationController?.sourceView = top.view
        activity.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 1.0, height: 1.0)
        top.present(activity, animated: true)
    }
}
