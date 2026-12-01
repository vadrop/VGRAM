import Foundation
import UIKit

// MARK: VGram — the app name shown under the Dynamic Island. On by default with "VGram" in white; the text and
// colour can be changed in VGram settings, or the label turned off.
public let vgIslandLabelChangedNotification = Notification.Name("vadogram.islandLabelChanged")

func vgIslandLabelEnabled() -> Bool {
    return (UserDefaults.standard.object(forKey: "vadogram.islandLabel") as? Bool) ?? true
}

/// `darkText`: the screen under the label is light (dark status bar). MARK: VGRAM — the label sits on its own plate
/// so it never blends into the screen: a black plate with white letters over a light screen, a white plate with
/// black letters over a dark one. A colour picked in the settings is kept for the letters; the plate then takes
/// black or white, whichever stands out against those letters.
func vgIslandLabelImage(darkText: Bool = false) -> UIImage? {
    var text = (UserDefaults.standard.string(forKey: "vadogram.islandLabelText") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    // A label saved as the old default "VGram" shows the name as it is written now.
    if text.isEmpty || text == "VGram" {
        text = "VGRAM"
    }
    if text.count > 24 {
        text = String(text.prefix(24))
    }
    let screenIsLight = darkText
    var plate: UIColor = screenIsLight ? .black : .white
    var color: UIColor = screenIsLight ? .white : .black
    if let hex = UserDefaults.standard.string(forKey: "vadogram.islandLabelColor"), hex.count == 6, let value = UInt32(hex, radix: 16) {
        let red = CGFloat((value >> 16) & 0xff) / 255.0
        let green = CGFloat((value >> 8) & 0xff) / 255.0
        let blue = CGFloat(value & 0xff) / 255.0
        color = UIColor(red: red, green: green, blue: blue, alpha: 1.0)
        let luminance = 0.299 * red + 0.587 * green + 0.114 * blue
        plate = luminance > 0.5 ? .black : .white
    }
    let font = UIFont.systemFont(ofSize: 11.0, weight: .bold)
    let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color, .kern: 0.6]
    let string = NSAttributedString(string: text, attributes: attributes)
    let bounds = string.boundingRect(with: CGSize(width: 300.0, height: 40.0), options: [.usesLineFragmentOrigin], context: nil)
    let horizontalPadding: CGFloat = 8.0
    let verticalPadding: CGFloat = 2.5
    let textSize = CGSize(width: ceil(bounds.width), height: ceil(bounds.height))
    let size = CGSize(width: textSize.width + horizontalPadding * 2.0, height: textSize.height + verticalPadding * 2.0)
    let renderer = UIGraphicsImageRenderer(size: size)
    return renderer.image { _ in
        plate.setFill()
        UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2.0).fill()
        string.draw(at: CGPoint(x: horizontalPadding, y: verticalPadding))
    }
}
