import Foundation

public enum AyuGramKeywordVerdict: Equatable {
    case pass
    case quiet
    case hide
}

public struct AyuGramNotificationRules: Codable, Equatable {
    public var quietHours = false
    public var quietStart: Int32 = 23 * 60
    public var quietEnd: Int32 = 8 * 60
    public var keywordFilter = false
    public var keywords: [String] = []
    public var keywordHide = true
    public var keywordMentions = true
    public var deletedAlerts = false
    public var editedAlerts = false
    public var chatDeletedAlerts = false
    public var alertsInGroups = false
    public var language = ""

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case quietHours, quietStart, quietEnd, keywordFilter, keywords, keywordHide, keywordMentions, deletedAlerts, editedAlerts, chatDeletedAlerts, alertsInGroups, language
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AyuGramNotificationRules()
        self.quietHours = try container.decodeIfPresent(Bool.self, forKey: .quietHours) ?? defaults.quietHours
        self.quietStart = AyuGramNotificationRules.clampMinute(try container.decodeIfPresent(Int32.self, forKey: .quietStart) ?? defaults.quietStart)
        self.quietEnd = AyuGramNotificationRules.clampMinute(try container.decodeIfPresent(Int32.self, forKey: .quietEnd) ?? defaults.quietEnd)
        self.keywordFilter = try container.decodeIfPresent(Bool.self, forKey: .keywordFilter) ?? defaults.keywordFilter
        self.keywords = AyuGramNotificationRules.cleanKeywords(try container.decodeIfPresent([String].self, forKey: .keywords) ?? defaults.keywords)
        self.keywordHide = try container.decodeIfPresent(Bool.self, forKey: .keywordHide) ?? defaults.keywordHide
        self.keywordMentions = try container.decodeIfPresent(Bool.self, forKey: .keywordMentions) ?? defaults.keywordMentions
        self.deletedAlerts = try container.decodeIfPresent(Bool.self, forKey: .deletedAlerts) ?? defaults.deletedAlerts
        self.editedAlerts = try container.decodeIfPresent(Bool.self, forKey: .editedAlerts) ?? defaults.editedAlerts
        self.chatDeletedAlerts = try container.decodeIfPresent(Bool.self, forKey: .chatDeletedAlerts) ?? defaults.chatDeletedAlerts
        self.alertsInGroups = try container.decodeIfPresent(Bool.self, forKey: .alertsInGroups) ?? defaults.alertsInGroups
        self.language = String((try container.decodeIfPresent(String.self, forKey: .language) ?? defaults.language).prefix(16))
    }

    public var alertsEnabled: Bool {
        return self.deletedAlerts || self.editedAlerts || self.chatDeletedAlerts
    }

    public static func clampMinute(_ value: Int32) -> Int32 {
        return max(0, min(24 * 60 - 1, value))
    }

    public static func contains(minute: Int32, start: Int32, end: Int32) -> Bool {
        if start == end {
            return true
        }
        if start < end {
            return minute >= start && minute < end
        }
        return minute >= start || minute < end
    }

    public func isQuiet(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard self.quietHours else {
            return false
        }
        let components = calendar.dateComponents([.hour, .minute], from: date)
        let minute = Int32((components.hour ?? 0) * 60 + (components.minute ?? 0))
        return AyuGramNotificationRules.contains(minute: minute, start: self.quietStart, end: self.quietEnd)
    }

    public static func fold(_ text: String) -> String {
        return text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }

    public func matchesKeywords(_ text: String) -> Bool {
        let haystack = AyuGramNotificationRules.fold(text)
        return self.keywords.contains(where: { haystack.contains(AyuGramNotificationRules.fold($0)) })
    }

    public func keywordVerdict(text: String, isMentionOrReply: Bool) -> AyuGramKeywordVerdict {
        guard self.keywordFilter, !self.keywords.isEmpty else {
            return .pass
        }
        if self.keywordMentions && isMentionOrReply {
            return .pass
        }
        if self.matchesKeywords(text) {
            return .pass
        }
        return self.keywordHide ? .hide : .quiet
    }

    public static let keywordLimit = 100
    public static let keywordLength = 64

    public static func cleanKeywords(_ values: [String]) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        for value in values {
            let trimmed = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(keywordLength))
            guard !trimmed.isEmpty, seen.insert(fold(trimmed)).inserted else {
                continue
            }
            result.append(trimmed)
            if result.count >= keywordLimit {
                break
            }
        }
        return result
    }

    public static func parseKeywords(_ input: String) -> [String] {
        let separators = CharacterSet(charactersIn: ",;\n")
        return cleanKeywords(input.components(separatedBy: separators))
    }

    public static func parseTime(_ input: String) -> Int32? {
        let parts = input.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: CharacterSet(charactersIn: ":.- "))
        guard !parts.isEmpty, parts.count <= 2, let hour = Int32(parts[0]), hour >= 0, hour <= 24 else {
            return nil
        }
        var minute: Int32 = 0
        if parts.count == 2 {
            guard let value = Int32(parts[1]), value >= 0, value < 60 else {
                return nil
            }
            minute = value
        }
        if hour == 24 {
            return minute == 0 ? 0 : nil
        }
        return hour * 60 + minute
    }

    public static func formatTime(_ minutes: Int32) -> String {
        let value = clampMinute(minutes)
        return String(format: "%02d:%02d", value / 60, value % 60)
    }
}

public extension AyuGramNotificationRules {
    static let didChange = Notification.Name("AyuGram.NotificationRules.didChange")
    static let storageKey = "swiftgram.ayuGram.notifications.v1"

    private static var isExtension: Bool {
        return Bundle.main.bundlePath.hasSuffix(".appex")
    }

    private static var groupDefaults: UserDefaults? {
        return UserDefaults(suiteName: APP_GROUP_IDENTIFIER)
    }

    private static func decode(_ data: Data?) -> AyuGramNotificationRules? {
        return data.flatMap { try? JSONDecoder().decode(AyuGramNotificationRules.self, from: $0) }
    }

    static var current: AyuGramNotificationRules {
        get {
            let group = groupDefaults
            if !isExtension, let data = UserDefaults.standard.data(forKey: storageKey) {
                if let group, group.data(forKey: storageKey) != data {
                    group.set(data, forKey: storageKey)
                }
                return decode(data) ?? AyuGramNotificationRules()
            }
            return decode(group?.data(forKey: storageKey)) ?? AyuGramNotificationRules()
        }
        set {
            var value = newValue
            value.keywords = cleanKeywords(value.keywords)
            value.quietStart = clampMinute(value.quietStart)
            value.quietEnd = clampMinute(value.quietEnd)
            guard let data = try? JSONEncoder().encode(value) else {
                return
            }
            if !isExtension {
                UserDefaults.standard.set(data, forKey: storageKey)
            }
            groupDefaults?.set(data, forKey: storageKey)
            NotificationCenter.default.post(name: didChange, object: nil)
        }
    }

    static func update(_ transform: (inout AyuGramNotificationRules) -> Void) {
        var value = current
        transform(&value)
        current = value
    }

    static func reloadFromStore() {
        guard !isExtension else {
            return
        }
        if let data = UserDefaults.standard.data(forKey: storageKey) {
            groupDefaults?.set(data, forKey: storageKey)
        } else {
            groupDefaults?.removeObject(forKey: storageKey)
        }
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    static func localized(_ key: String, language: String, fallback: String) -> String {
        var bundle = Bundle.main
        if isExtension {
            let appURL = Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent()
            bundle = Bundle(url: appURL) ?? Bundle.main
        }
        var candidates: [String] = []
        if !language.isEmpty {
            candidates.append(language)
        }
        candidates.append(contentsOf: Locale.preferredLanguages.prefix(2).map { String($0.prefix(2)) })
        candidates.append("en")
        for code in candidates {
            if let path = bundle.path(forResource: "SGLocalizable", ofType: "strings", inDirectory: nil, forLocalization: code),
               let table = NSDictionary(contentsOfFile: path) as? [String: String],
               let value = table[key], !value.isEmpty {
                return value
            }
        }
        return fallback
    }
}
