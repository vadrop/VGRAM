// MARK: VGRAM — ported from AyuGram iOS by mapix (github.com/mapix3/AyuGram-iOS, build-223501, GPL-2.0): when the phone
// is warm or in Low Power Mode, animations run at a lower frame rate (60, then 30 fps), so it heats less.
import Foundation
import UIKit

public enum AyuGramThermalTier: Int, Comparable {
    case nominal = 0
    case fair = 1
    case serious = 2
    case critical = 3

    public static func <(lhs: AyuGramThermalTier, rhs: AyuGramThermalTier) -> Bool {
        return lhs.rawValue < rhs.rawValue
    }
}

public enum AyuGramThermalBudget {
    public static var tier: AyuGramThermalTier {
        let info = ProcessInfo.processInfo
        switch info.thermalState {
        case .critical:
            return .critical
        case .serious:
            return .serious
        case .fair:
            return .fair
        default:
            return info.isLowPowerModeEnabled ? .fair : .nominal
        }
    }

    public static var maxFramesPerSecond: Int {
        switch AyuGramThermalBudget.tier {
        case .nominal:
            return 120
        case .fair:
            return 60
        case .serious, .critical:
            return 30
        }
    }

    public static var allowsBlurAndLens: Bool {
        return AyuGramThermalBudget.tier == .nominal
    }

    public static var allowsMetalEffects: Bool {
        return AyuGramThermalBudget.tier < .serious
    }

    public static var allowsDecorativeMotion: Bool {
        return AyuGramThermalBudget.tier < .serious
    }

    public static var allowsVideoPlayback: Bool {
        return AyuGramThermalBudget.tier < .serious
    }

    public static var metalScaleFactor: CGFloat {
        switch AyuGramThermalBudget.tier {
        case .nominal:
            return 1.0
        case .fair:
            return 0.67
        case .serious, .critical:
            return 0.5
        }
    }

    public static func observe(_ handler: @escaping () -> Void) -> [NSObjectProtocol] {
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            ProcessInfo.thermalStateDidChangeNotification,
            Notification.Name.NSProcessInfoPowerStateDidChange
        ]
        return names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main, using: { _ in
                handler()
            })
        }
    }
}
