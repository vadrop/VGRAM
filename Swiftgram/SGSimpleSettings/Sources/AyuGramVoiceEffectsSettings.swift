import Foundation

public enum AyuGramVoicePreset: Int32, CaseIterable {
    case off
    case deeper
    case higher
    case chipmunk
    case giant

    public var cents: Float {
        switch self {
        case .off:
            return 0.0
        case .deeper:
            return -400.0
        case .higher:
            return 400.0
        case .chipmunk:
            return 900.0
        case .giant:
            return -900.0
        }
    }

    public var titleKey: String {
        switch self {
        case .off:
            return "Ayu.VoiceFx.Preset.Off"
        case .deeper:
            return "Ayu.VoiceFx.Preset.Deeper"
        case .higher:
            return "Ayu.VoiceFx.Preset.Higher"
        case .chipmunk:
            return "Ayu.VoiceFx.Preset.Chipmunk"
        case .giant:
            return "Ayu.VoiceFx.Preset.Giant"
        }
    }
}

public enum AyuGramBleepLanguage: Int32, CaseIterable {
    case auto
    case russian
    case ukrainian
    case english

    public var titleKey: String {
        switch self {
        case .auto:
            return "Ayu.VoiceFx.Language.Auto"
        case .russian:
            return "Ayu.VoiceFx.Language.Russian"
        case .ukrainian:
            return "Ayu.VoiceFx.Language.Ukrainian"
        case .english:
            return "Ayu.VoiceFx.Language.English"
        }
    }

    public var localeIdentifier: String {
        switch self {
        case .auto:
            for language in Locale.preferredLanguages {
                let code = language.lowercased()
                if code.hasPrefix("ru") {
                    return "ru-RU"
                } else if code.hasPrefix("uk") {
                    return "uk-UA"
                } else if code.hasPrefix("en") {
                    return "en-US"
                }
            }
            return "ru-RU"
        case .russian:
            return "ru-RU"
        case .ukrainian:
            return "uk-UA"
        case .english:
            return "en-US"
        }
    }
}

public struct AyuGramVoiceEffectsSettings: Codable, Equatable {
    public static let didChange = Notification.Name("AyuGram.VoiceEffects.didChange")
    public static let storageKey = "swiftgram.ayuGram.voiceFx.v1"
    public static let bandFrequencies: [Double] = [100.0, 300.0, 800.0, 2000.0, 5000.0, 10000.0]
    public static let bandCount = 6

    private enum LegacyKeys: String, CodingKey {
        case bass
        case mid
        case treble
    }

    public var preset: Int32 = 0
    public var robot = false
    public var equalizer = false
    public var bands: [Int32] = [Int32](repeating: 0, count: 6)
    public var bleep = false
    public var bleepLanguage: Int32 = 0
    public var bleepWords = ""
    public var previewBeforeSending = true

    public init() {
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AyuGramVoiceEffectsSettings()
        self.preset = try container.decodeIfPresent(Int32.self, forKey: .preset) ?? defaults.preset
        self.robot = try container.decodeIfPresent(Bool.self, forKey: .robot) ?? defaults.robot
        self.equalizer = try container.decodeIfPresent(Bool.self, forKey: .equalizer) ?? defaults.equalizer
        if let bands = try container.decodeIfPresent([Int32].self, forKey: .bands) {
            self.bands = AyuGramVoiceEffectsSettings.normalizedBands(bands)
        } else {
            let legacy = try decoder.container(keyedBy: LegacyKeys.self)
            let bass = AyuGramVoiceEffectsSettings.clampGain(try legacy.decodeIfPresent(Int32.self, forKey: .bass) ?? 0)
            let mid = AyuGramVoiceEffectsSettings.clampGain(try legacy.decodeIfPresent(Int32.self, forKey: .mid) ?? 0)
            let treble = AyuGramVoiceEffectsSettings.clampGain(try legacy.decodeIfPresent(Int32.self, forKey: .treble) ?? 0)
            self.bands = [bass, bass / 2, mid, mid, treble / 2, treble]
        }
        self.bleep = try container.decodeIfPresent(Bool.self, forKey: .bleep) ?? defaults.bleep
        self.bleepLanguage = try container.decodeIfPresent(Int32.self, forKey: .bleepLanguage) ?? defaults.bleepLanguage
        self.bleepWords = String((try container.decodeIfPresent(String.self, forKey: .bleepWords) ?? defaults.bleepWords).prefix(2000))
        self.previewBeforeSending = try container.decodeIfPresent(Bool.self, forKey: .previewBeforeSending) ?? defaults.previewBeforeSending
    }

    public static func clampGain(_ value: Int32) -> Int32 {
        return max(-12, min(12, value))
    }

    public static func normalizedBands(_ values: [Int32]) -> [Int32] {
        var result = values.prefix(bandCount).map { clampGain($0) }
        while result.count < bandCount {
            result.append(0)
        }
        return result
    }

    public func band(_ index: Int) -> Int32 {
        return index >= 0 && index < self.bands.count ? self.bands[index] : 0
    }

    public mutating func setBand(_ index: Int, _ value: Int32) {
        var values = AyuGramVoiceEffectsSettings.normalizedBands(self.bands)
        if index >= 0 && index < values.count {
            values[index] = AyuGramVoiceEffectsSettings.clampGain(value)
        }
        self.bands = values
    }

    public var voicePreset: AyuGramVoicePreset {
        return AyuGramVoicePreset(rawValue: self.preset) ?? .off
    }

    public var language: AyuGramBleepLanguage {
        return AyuGramBleepLanguage(rawValue: self.bleepLanguage) ?? .auto
    }

    public var hasEqualizer: Bool {
        return self.equalizer && self.bands.contains(where: { $0 != 0 })
    }

    public var isActive: Bool {
        return self.voicePreset != .off || self.robot || self.hasEqualizer || self.bleep
    }

    public var customWords: [String] {
        let separators = CharacterSet(charactersIn: ",;\n")
        return self.bleepWords.components(separatedBy: separators).map {
            $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased().replacingOccurrences(of: "ё", with: "е")
        }.filter { !$0.isEmpty }
    }

    public static var current: AyuGramVoiceEffectsSettings {
        get {
            guard let data = UserDefaults.standard.data(forKey: storageKey), let value = try? JSONDecoder().decode(AyuGramVoiceEffectsSettings.self, from: data) else {
                return AyuGramVoiceEffectsSettings()
            }
            return value
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                UserDefaults.standard.set(data, forKey: storageKey)
            }
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    public static func update(_ f: (inout AyuGramVoiceEffectsSettings) -> Void) {
        var value = self.current
        f(&value)
        self.current = value
    }
}
