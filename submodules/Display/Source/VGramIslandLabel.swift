import Foundation
import UIKit

// MARK: VGram — the app name shown under the Dynamic Island. On by default with "VGram" in white; the text and
// colour can be changed in VGram settings, or the label turned off.
public let vgIslandLabelChangedNotification = Notification.Name("vadogram.islandLabelChanged")

func vgIslandLabelEnabled() -> Bool {
    return (UserDefaults.standard.object(forKey: "vadogram.islandLabel") as? Bool) ?? true
}

/// `darkText`: the screen under the label is light (dark status bar), so the label is drawn dark. Used when the colour
/// is "auto", the default: dark on a light theme, white on a dark one.
func vgIslandLabelImage(darkText: Bool = false) -> UIImage? {
    var text = (UserDefaults.standard.string(forKey: "vadogram.islandLabelText") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    // A label saved as the old default "VGram" shows the name as it is written now.
    if text.isEmpty || text == "VGram" {
        text = "VGRAM"
    }
    if text.count > 24 {
        text = String(text.prefix(24))
    }
    var color = darkText ? UIColor.black : UIColor.white
    if let hex = UserDefaults.standard.string(forKey: "vadogram.islandLabelColor"), hex.count == 6, let value = UInt32(hex, radix: 16) {
        color = UIColor(red: CGFloat((value >> 16) & 0xff) / 255.0, green: CGFloat((value >> 8) & 0xff) / 255.0, blue: CGFloat(value & 0xff) / 255.0, alpha: 1.0)
    }
    let font = UIFont.systemFont(ofSize: 11.0, weight: .semibold)
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .kern: 0.4]
    let string = NSAttributedString(string: text, attributes: attributes)
    let bounds = string.boundingRect(with: CGSize(width: 300.0, height: 40.0), options: [.usesLineFragmentOrigin], context: nil)
    let size = CGSize(width: ceil(bounds.width) + 2.0, height: ceil(bounds.height))
    let renderer = UIGraphicsImageRenderer(size: size)
    return renderer.image { _ in
        string.draw(at: CGPoint(x: 1.0, y: 0.0))
    }
}
