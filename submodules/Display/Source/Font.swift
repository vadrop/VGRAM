import Foundation
import UIKit

public struct Font {
    public enum Design {
        case regular
        case serif
        case monospace
        case round
        case camera
        
        var key: String {
            switch self {
            case .regular:
                return "regular"
            case .serif:
                return "serif"
            case .monospace:
                return "monospace"
            case .round:
                return "round"
            case .camera:
                return "camera"
            }
        }
    }
    
    public struct Traits: OptionSet {
        public var rawValue: Int32
        
        public init(rawValue: Int32) {
            self.rawValue = rawValue
        }
        
        public init() {
            self.rawValue = 0
        }
        
        public static let italic = Traits(rawValue: 1 << 0)
        public static let monospacedNumbers = Traits(rawValue: 1 << 1)
        public static let alternateDollarSign = Traits(rawValue: 1 << 2)
    }
    
    public enum Width {
        case standard
        case condensed
        case compressed
        case expanded
        
        @available(iOS 16.0, *)
        var width: UIFont.Width {
            switch self {
            case .standard:
                return .standard
            case .condensed:
                return .condensed
            case .compressed:
                return .compressed
            case .expanded:
                return .expanded
            }
        }
        
        var key: String {
            switch self {
            case .standard:
                return "standard"
            case .condensed:
                return "condensed"
            case .compressed:
                return "compressed"
            case .expanded:
                return "expanded"
            }
        }
    }
    
    public enum Weight {
        case regular
        case thin
        case light
        case medium
        case semibold
        case bold
        case heavy
        
        var isBold: Bool {
            switch self {
                case .medium, .semibold, .bold, .heavy:
                    return true
                default:
                    return false
            }
        }
        
        var weight: UIFont.Weight {
            switch self {
                case .thin:
                    return .thin
                case .light:
                    return .light
                case .medium:
                    return .medium
                case .semibold:
                    return .semibold
                case .bold:
                    return .bold
                case .heavy:
                    return .heavy
                default:
                    return .regular
            }
        }
        
        var key: String {
            switch self {
            case .regular:
                return "regular"
            case .thin:
                return "thin"
            case .light:
                return "light"
            case .medium:
                return "medium"
            case .semibold:
                return "semibold"
            case .bold:
                return "bold"
            case .heavy:
                return "heavy"
            }
        }
    }
    
    private final class Cache {
        private var lock: pthread_rwlock_t
        private var fonts: [String: UIFont] = [:]
        
        init() {
            self.lock = pthread_rwlock_t()
            let status = pthread_rwlock_init(&self.lock, nil)
            assert(status == 0)
        }
        
        func get(_ key: String) -> UIFont? {
            let font: UIFont?
            pthread_rwlock_rdlock(&self.lock)
            font = self.fonts[key]
            pthread_rwlock_unlock(&self.lock)
            return font
        }
        
        func set(_ font: UIFont, key: String) {
            pthread_rwlock_wrlock(&self.lock)
            self.fonts[key] = font
            pthread_rwlock_unlock(&self.lock)
        }
    }

    private static let cache = Cache()
    
    public static func with(size: CGFloat, design: Design = .regular, weight: Weight = .regular, width: Width = .standard, traits: Traits = []) -> UIFont {
        let key = "\(size)_\(design.key)_\(weight.key)_\(width.key)_\(traits.rawValue)"
        
        if let cachedFont = self.cache.get(key) {
            return cachedFont
        }
        if #available(iOS 13.0, *), design != .camera {
            let descriptor: UIFontDescriptor
            if #available(iOS 14.0, *) {
                descriptor = UIFont.systemFont(ofSize: size).fontDescriptor
            } else {
                descriptor = UIFont.systemFont(ofSize: size, weight: weight.weight).fontDescriptor
            }

            var symbolicTraits = descriptor.symbolicTraits
            if traits.contains(.italic) {
                symbolicTraits.insert(.traitItalic)
            }
            var updatedDescriptor: UIFontDescriptor? = descriptor.withSymbolicTraits(symbolicTraits)
            var featureSettings: [[String: Any]] = []
            if traits.contains(.monospacedNumbers) {
                featureSettings.append([
                    UIFontDescriptor.FeatureKey.type.rawValue: kNumberSpacingType,
                    UIFontDescriptor.FeatureKey.selector.rawValue: kMonospacedNumbersSelector
                ])
            }
            if traits.contains(.alternateDollarSign) {
                featureSettings.append([
                    kCTFontOpenTypeFeatureTag as String: "cv09",
                    kCTFontOpenTypeFeatureValue as String: 1
                ])
            }
            if !featureSettings.isEmpty {
                updatedDescriptor = updatedDescriptor?.addingAttributes([
                    UIFontDescriptor.AttributeName.featureSettings: featureSettings
                ])
            }
            switch design {
                case .serif:
                    updatedDescriptor = updatedDescriptor?.withDesign(.serif)
                case .monospace:
                    updatedDescriptor = updatedDescriptor?.withDesign(.monospaced)
                case .round:
                    updatedDescriptor = updatedDescriptor?.withDesign(.rounded)
                default:
                    updatedDescriptor = updatedDescriptor?.withDesign(.default)
            }
            if #available(iOS 14.0, *) {
                if weight != .regular {
                    updatedDescriptor = updatedDescriptor?.addingAttributes([
                        UIFontDescriptor.AttributeName.traits: [UIFontDescriptor.TraitKey.weight: weight.weight]
                    ])
                }
            }
            if #available(iOS 16.0, *) {
                if width != .standard {
                    updatedDescriptor = updatedDescriptor?.addingAttributes([
                        UIFontDescriptor.AttributeName.traits: [UIFontDescriptor.TraitKey.width: width.width]
                    ])
                }
            }
            
            let font: UIFont
            if let updatedDescriptor = updatedDescriptor {
                font = UIFont(descriptor: updatedDescriptor, size: size)
            } else {
                font = UIFont(descriptor: descriptor, size: size)
            }
            
            self.cache.set(font, key: key)
            
            return font
        } else {
            let font: UIFont
            switch design {
                case .regular, .round:
                    if traits.contains(.italic) {
                        if let descriptor = UIFont.systemFont(ofSize: size, weight: weight.weight).fontDescriptor.withSymbolicTraits([.traitItalic]) {
                            font = UIFont(descriptor: descriptor, size: size)
                        } else {
                            font = UIFont.italicSystemFont(ofSize: size)
                        }
                    } else {
                        return UIFont.systemFont(ofSize: size, weight: weight.weight)
                    }
                case .serif:
                    if weight.isBold && traits.contains(.italic) {
                        font = UIFont(name: "Georgia-BoldItalic", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    } else if weight.isBold {
                        font = UIFont(name: "Georgia-Bold", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    } else if traits.contains(.italic) {
                        font = UIFont(name: "Georgia-Italic", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    } else {
                        font = UIFont(name: "Georgia", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    }
                case .monospace:
                    if weight.isBold && traits.contains(.italic) {
                        font = UIFont(name: "Menlo-BoldItalic", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    } else if weight.isBold {
                        font = UIFont(name: "Menlo-Bold", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    } else if traits.contains(.italic) {
                        font = UIFont(name: "Menlo-Italic", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    } else {
                        font = UIFont(name: "Menlo", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
                    }
                case .camera:
                    func encodeText(string: String, key: Int16) -> String {
                        let nsString = string as NSString
                        let result = NSMutableString()
                        for i in 0 ..< nsString.length {
                            var c: unichar = nsString.character(at: i)
                            c = unichar(Int16(c) + key)
                            result.append(NSString(characters: &c, length: 1) as String)
                        }
                        return result as String
                    }
                    if case .semibold = weight {
                        font = UIFont(name: encodeText(string: "TGDbnfsb.Tfnjcpme", key: -1), size: size) ?? UIFont.systemFont(ofSize: size, weight: weight.weight)
                    } else {
                        font = UIFont(name: encodeText(string: "TGDbnfsb.Sfhvmbs", key: -1), size: size) ?? UIFont.systemFont(ofSize: size, weight: weight.weight)
                    }
            }
            
            self.cache.set(font, key: key)
            
            return font
        }
    }
    
    public static func regular(_ size: CGFloat) -> UIFont {
        if let font = vgAppFont(size: size, weight: .regular) { return font } // MARK: VGram
        return UIFont.systemFont(ofSize: size)
    }
    
    public static func medium(_ size: CGFloat) -> UIFont {
        if let font = vgAppFont(size: size, weight: .medium) { return font } // MARK: VGram
        return UIFont.systemFont(ofSize: size, weight: UIFont.Weight.medium)
    }
    
    public static func semibold(_ size: CGFloat) -> UIFont {
        if let font = vgAppFont(size: size, weight: .semibold) { return font } // MARK: VGram
        return UIFont.systemFont(ofSize: size, weight: UIFont.Weight.semibold)
    }
    
    public static func bold(_ size: CGFloat) -> UIFont {
        if let font = vgAppFont(size: size, weight: .bold) { return font } // MARK: VGram
        if #available(iOS 8.2, *) {
            return UIFont.boldSystemFont(ofSize: size)
        } else {
            return CTFontCreateWithName("HelveticaNeue-Bold" as CFString, size, nil)
        }
    }
    
    public static func heavy(_ size: CGFloat) -> UIFont {
        return self.with(size: size, design: .regular, weight: .heavy, traits: [])
    }
    
    public static func light(_ size: CGFloat) -> UIFont {
        return UIFont.systemFont(ofSize: size, weight: UIFont.Weight.light)
    }
    
    public static func semiboldItalic(_ size: CGFloat) -> UIFont {
        if let descriptor = UIFont.systemFont(ofSize: size).fontDescriptor.withSymbolicTraits([.traitBold, .traitItalic]) {
            return UIFont(descriptor: descriptor, size: size)
        } else {
            return UIFont.italicSystemFont(ofSize: size)
        }
    }
    
    public static func mediumItalic(_ size: CGFloat) -> UIFont {
        if let descriptor = UIFont.systemFont(ofSize: size, weight: .medium).fontDescriptor.withSymbolicTraits([.traitItalic]) {
            return UIFont(descriptor: descriptor, size: size)
        } else {
            return UIFont.italicSystemFont(ofSize: size)
        }
    }
    
    public static func monospace(_ size: CGFloat) -> UIFont {
        return UIFont(name: "Menlo-Regular", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
    }
    
    public static func semiboldMonospace(_ size: CGFloat) -> UIFont {
        return UIFont(name: "Menlo-Bold", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
    }
    
    public static func italicMonospace(_ size: CGFloat) -> UIFont {
        return UIFont(name: "Menlo-Italic", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
    }
    
    public static func semiboldItalicMonospace(_ size: CGFloat) -> UIFont {
        return UIFont(name: "Menlo-BoldItalic", size: size - 1.0) ?? UIFont.systemFont(ofSize: size)
    }
    
    public static func italic(_ size: CGFloat) -> UIFont {
        return UIFont.italicSystemFont(ofSize: size)
    }
}

public extension NSAttributedString {
    convenience init(string: String, font: UIFont? = nil, textColor: UIColor = UIColor.black, paragraphAlignment: NSTextAlignment? = nil) {
        var attributes: [NSAttributedString.Key: AnyObject] = [:]
        if let font = font {
            attributes[NSAttributedString.Key.font] = font
        }
        attributes[NSAttributedString.Key.foregroundColor] = textColor
        if let paragraphAlignment = paragraphAlignment {
            let paragraphStyle = NSMutableParagraphStyle()
            paragraphStyle.alignment = paragraphAlignment
            attributes[NSAttributedString.Key.paragraphStyle] = paragraphStyle
        }
        self.init(string: string, attributes: attributes)
    }
}

// MARK: VGram — one font for the whole app (idea from AorusGram, own code). Read once at launch from
// "vadogram.appFont": 0 system, 1 SF Rounded, 2 New York, 3 SF Mono, 4 Avenir Next, 5 Georgia, 6 Helvetica Neue,
// 7 Arial Rounded. A change applies after a restart. Fonts are cached, so layout stays fast.
private let vgAppFontChoice: Int = UserDefaults.standard.integer(forKey: "vadogram.appFont")
private var vgAppFontCache: [String: UIFont] = [:]
private let vgAppFontLock = NSLock()

private func vgAppFont(size: CGFloat, weight: UIFont.Weight) -> UIFont? {
    if vgAppFontChoice == 0 {
        return nil
    }
    let key = "\(size)_\(weight.rawValue)"
    vgAppFontLock.lock()
    if let cached = vgAppFontCache[key] {
        vgAppFontLock.unlock()
        return cached
    }
    vgAppFontLock.unlock()
    let font = vgMakeAppFont(choice: vgAppFontChoice, size: size, weight: weight)
    if let font {
        vgAppFontLock.lock()
        vgAppFontCache[key] = font
        vgAppFontLock.unlock()
    }
    return font
}

// Positions are persisted in settings and backups. Append new families only.
private let vgExtraFaces: [(name: String, regular: String, bold: String)] = [
    ("Avenir", "Avenir-Book", "Avenir-Heavy"),
    ("Avenir Next Condensed", "AvenirNextCondensed-Regular", "AvenirNextCondensed-DemiBold"),
    ("Helvetica", "Helvetica", "Helvetica-Bold"),
    ("Arial", "ArialMT", "Arial-BoldMT"),
    ("Verdana", "Verdana", "Verdana-Bold"),
    ("Trebuchet MS", "TrebuchetMS", "TrebuchetMS-Bold"),
    ("Times New Roman", "TimesNewRomanPSMT", "TimesNewRomanPS-BoldMT"),
    ("Palatino", "Palatino-Roman", "Palatino-Bold"),
    ("Baskerville", "Baskerville", "Baskerville-Bold"),
    ("Iowan Old Style", "IowanOldStyle-Roman", "IowanOldStyle-Bold"),
    ("Charter", "Charter-Roman", "Charter-Bold"),
    ("Menlo", "Menlo-Regular", "Menlo-Bold"),
    ("Courier New", "CourierNewPSMT", "CourierNewPS-BoldMT"),
    ("Courier", "Courier", "Courier-Bold"),
    ("Gill Sans", "GillSans", "GillSans-Bold"),
    ("Optima", "Optima-Regular", "Optima-Bold"),
    ("Futura", "Futura-Medium", "Futura-Bold"),
    ("Didot", "Didot", "Didot-Bold"),
    ("American Typewriter", "AmericanTypewriter", "AmericanTypewriter-Bold"),
    ("Hoefler Text", "HoeflerText-Regular", "HoeflerText-Black"),
    ("Chalkboard SE", "ChalkboardSE-Regular", "ChalkboardSE-Bold"),
    ("Noteworthy", "Noteworthy-Light", "Noteworthy-Bold"),
    ("Marker Felt", "MarkerFelt-Thin", "MarkerFelt-Wide"),
    ("Snell Roundhand", "SnellRoundhand", "SnellRoundhand-Bold"),
    ("PT Sans", "PTSans-Regular", "PTSans-Bold"),
    ("PT Serif", "PTSerif-Regular", "PTSerif-Bold")
]
private let vgSystemFaces = ["SF Pro · Apple", "SF Rounded", "New York", "SF Mono", "Avenir Next", "Georgia", "Helvetica Neue", "Arial Rounded", "SF Pro Condensed", "SF Pro Expanded", "SF Pro Compressed"]
private let vgFontNames = vgSystemFaces + vgExtraFaces.map { $0.name }
public let vgAvailableFonts = vgFontNames.indices.filter { $0 == 0 || vgMakeAppFont(choice: $0, size: 17, weight: .regular) != nil }

public func vgFontTitle(_ choice: Int) -> String {
    return vgFontNames.indices.contains(choice) ? vgFontNames[choice] : vgFontNames[0]
}

public func vgMakeAppFont(choice: Int, size: CGFloat, weight: UIFont.Weight) -> UIFont? {
    let isBold = weight.rawValue >= UIFont.Weight.semibold.rawValue
    let isMedium = !isBold && weight.rawValue >= UIFont.Weight.medium.rawValue
    func design(_ design: UIFontDescriptor.SystemDesign) -> UIFont? {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        guard let descriptor = base.fontDescriptor.withDesign(design) else {
            return nil
        }
        return UIFont(descriptor: descriptor, size: size)
    }
    switch choice {
    case 1:
        return design(.rounded)
    case 2:
        return design(.serif)
    case 3:
        return design(.monospaced)
    case 4:
        return UIFont(name: isBold ? "AvenirNext-DemiBold" : (isMedium ? "AvenirNext-Medium" : "AvenirNext-Regular"), size: size)
    case 5:
        return UIFont(name: isBold ? "Georgia-Bold" : "Georgia", size: size)
    case 6:
        return UIFont(name: isBold ? "HelveticaNeue-Bold" : (isMedium ? "HelveticaNeue-Medium" : "HelveticaNeue"), size: size)
    case 7:
        return UIFont(name: "ArialRoundedMTBold", size: size)
    case 8 ... 10:
        if #available(iOS 16.0, *) {
            let widths: [UIFont.Width] = [.condensed, .expanded, .compressed]
            return UIFont.systemFont(ofSize: size, weight: weight, width: widths[choice - 8])
        }
        return nil
    default:
        guard choice >= vgSystemFaces.count, vgFontNames.indices.contains(choice) else { return nil }
        let face = vgExtraFaces[choice - vgSystemFaces.count]
        if isBold, let bold = UIFont(name: face.bold, size: size) { return bold }
        return UIFont(name: face.regular, size: size)
    }
}
