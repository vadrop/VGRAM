import Foundation
import UIKit

// MARK: VGram — the app name shown under the Dynamic Island. On by default with "VGram" in white; the text and
// colour can be changed in VGram settings, or the label turned off.
public let vgIslandLabelChangedNotification = Notification.Name("vadogram.islandLabelChanged")

// The branding is part of the mod UI and never an exception to its mask.
func vgIslandLabelEnabled() -> Bool {
    return !UserDefaults.standard.bool(forKey: "vadogram.hideModButton")
}

/// `darkText`: the screen under the label is light (dark status bar). MARK: VGRAM — the label sits on its own plate
/// so it never blends into the screen: a black plate with white letters over a light screen, a white plate with
/// black letters over a dark one. A colour picked in the settings is kept for the letters; the plate then takes
/// black or white, whichever stands out against those letters.
func vgIslandLabelImage(darkText: Bool = false) -> UIImage? {
    // MARK: VGRAM — the label always reads VGRAM; only its colour can be changed (the user's wish).
    let text = "VGRAM"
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
    let crystal = VGQuartz.enabled && VGQuartz.strength > 0
    if crystal && UserDefaults.standard.string(forKey: "vadogram.islandLabelColor")?.count != 6 {
        plate = UIColor(white: darkText ? 0.91 : 0.105, alpha: 0.94)
        color = VGQuartz.tint(VGQuartz.color, dark: !darkText)
        if VGQuartz.color == 0xff808080 { color = darkText ? .black : .white }
    }
    let material = VGMaterial.current
    if material != nil && UserDefaults.standard.string(forKey: "vadogram.islandLabelColor")?.count != 6 {
        plate = VGMaterial.color(material == .aurora ? 0x203858 : 0x22232a, 0.9)
        color = UIColor.white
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
    return renderer.image { canvas in
        if let material, crystal {
            let frame = CGRect(origin: .zero, size: size).insetBy(dx: 0.6, dy: 0.6)
            let shape = material.outline(frame, radius: material == .aurora ? frame.height / 2 : 5, surface: .badge)
            plate.setFill()
            shape.fill()
            string.draw(at: CGPoint(x: horizontalPadding, y: verticalPadding))
            return
        }
        if crystal {
            let rim = VGQuartz.badgeImage(size: size, radius: 5, dark: !darkText, color: VGQuartz.color)
            let rect = CGRect(origin: .zero, size: size)
            let c = canvas.cgContext
            c.saveGState()
            c.setShadow(offset: .zero, blur: 3, color: VGQuartz.tint(VGQuartz.color, dark: !darkText).cgColor)
            plate.setFill()
            UIBezierPath(roundedRect: rect.insetBy(dx: 1.2, dy: 1.2), cornerRadius: 4).fill()
            c.restoreGState()
            rim.draw(in: rect, blendMode: .normal, alpha: VGQuartz.strength)
            string.draw(at: CGPoint(x: horizontalPadding, y: verticalPadding))
            return
        }
        plate.setFill()
        UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: size.height / 2.0).fill()
        string.draw(at: CGPoint(x: horizontalPadding, y: verticalPadding))
    }
}
