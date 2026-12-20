import Foundation

public enum AyuGramFloatingCorner: Int, CaseIterable {
    case topLeft
    case topRight
    case bottomLeft
    case bottomRight

    public static let didChange = Notification.Name("AyuGram.FloatingCorner.didChange")

    private static let key = "ayugram.floating.corner"

    public static var current: AyuGramFloatingCorner {
        get {
            guard let value = UserDefaults.standard.object(forKey: key) as? Int, let corner = AyuGramFloatingCorner(rawValue: value) else {
                return .bottomRight
            }
            return corner
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: key)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    public var isLeft: Bool {
        return self == .topLeft || self == .bottomLeft
    }

    public var isTop: Bool {
        return self == .topLeft || self == .topRight
    }

    public var titleKey: String {
        switch self {
        case .topLeft:
            return "Ayu.Floating.TopLeft"
        case .topRight:
            return "Ayu.Floating.TopRight"
        case .bottomLeft:
            return "Ayu.Floating.BottomLeft"
        case .bottomRight:
            return "Ayu.Floating.BottomRight"
        }
    }
}
