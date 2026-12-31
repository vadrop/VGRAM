import Foundation
import CoreFoundation

/// A migration is an explicit list of removals, not a reset to factory defaults.
/// Retire only known obsolete settings. Keep moved controls reachable by migrating their pin IDs.
public enum VGRAMSettingsSchema {
    private static let version = 5
    private static let versionKey = "vg.settingsSchema.version"
    private static let retiredKeys = [
        "vg.material", "vg.quartz", "vg.quartz.power",
        "vadogram.updateLastCheck", "vadogram.updateLatestBuild", "vadogram.updateLatestURL",
        "vadogram.whatsNew.lastBuild" // retired automatic startup changelog
    ]
    private static let retiredPins: Set<String> = [
        "list/hub/vipnConnect", // removed Connect ViPN; preserve trial/channel and their favorites
        "theme/0/checkmark.circle.fill", // obsolete manual Apply
        "theme/0/vg.quartz", "theme/0/vg.quartz.power", "theme/0/neon" // retired finish controls
    ]
    private static let schedulePin = "pin/ghost/schedule"
    private static let movedSchedulePins = ["theme/2/vg.schedule", "theme/2/vg.start", "theme/2/vg.end"]
    // The seven former white-background choices are the same characters in
    // the new collection. Keep their saved favorites and labels, not duplicates.
    private static let iconPinPrefix = "theme/1/"
    private static let iconPinAliases = [
        "VGShade4": "VGQuartz", "VGShade9": "VGShade1", "VGShade5": "VGShade8",
        "VGShade10": "VGShade2", "VGShade11": "VGShade3", "VGShade12": "VGShade6",
        "VGShade13": "VGShade7", "SGDefault": "VGQuartz"
    ]
    private static let iconPinIDs: Set<String> = ["VGQuartz", "VGShade1", "VGShade8", "VGShade2", "VGShade3", "VGShade6", "VGShade7", "VGOrbWhite", "VGOrbBlack"]
    private static let pins = "vadogram.quickPins"
    private static let labels = "vadogram.quickPinLabels"

    // Single source for history keys and their labels. Positional translations
    // used to crash in Russian once schedule options changed the indices.
    static let styleFields: [(key: String, ru: String, en: String)] = [
        ("vg.quartz.custom", "Свой цвет", "Custom color"),
        ("vadogram.gradientTheme", "Цвет темы", "Theme color"),
        ("vg.glass", "Прозрачность", "Transparency"),
        ("vg.blur", "Размытие", "Blur"),
        ("vg.tabs", "Вкладки", "Tabs"),
        ("vg.ring", "Обводка", "Outline"),
        ("vg.swipe", "Свайпы", "Swipes"),
        ("vg.appear", "Сообщения", "Messages"),
        ("vadogram.sendAnimation", "Отправка", "Send animation"),
        ("vg.appearance", "Режим темы", "Appearance"),
        ("vg.schedule", "Расписание", "Schedule"),
        ("vg.start", "Начало", "Start"),
        ("vg.end", "Конец", "End"),
        ("vg.scheduleDays", "Дни расписания", "Schedule days"),
        ("vg.scheduleFeatures", "Функции по расписанию", "Scheduled features"),
        ("vg.player", "Плеер", "Player"),
        ("vg.spectrum", "Спектр", "Spectrum"),
        ("vg.fade", "Переход", "Transition"),
        ("vadogram.quickPins", "Избранное", "Favorites"),
        ("vadogram.quickPinLabels", "Подписи", "Labels")
    ]

    static func changedStyleTitles(_ old: [String: Any], _ new: [String: Any], russian: Bool) -> [String] {
        return styleFields.compactMap { item in
            let a = old[item.key] as? NSObject
            let b = new[item.key] as? NSObject
            if a == nil && b == nil { return nil }
            if let a, let b, a.isEqual(b) { return nil }
            return russian ? item.ru : item.en
        }
    }

    static let oldBookmarkKey = "vadogram.bookmarks"
    static let bookmarkMenuKey = "vadogram.bookmarksMenuEnabled"
    static let disableSnapshotKey = "vadogram.disableAllSnapshot"

    /// Old builds stored both a message list and a switch at the same address.
    /// Migrate *only* CFBoolean. A personal bookmark array is neither a setting
    /// nor a switch and must stay exactly where the existing list reads it.
    static func booleanValue(_ value: Any?) -> Bool? {
        guard let value = value as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID() else { return nil }
        return value.boolValue
    }

    static func canStartTemporaryDisable(defaults: UserDefaults) -> Bool {
        return defaults.object(forKey: disableSnapshotKey) == nil
    }

    static func isPortable(key: String, value: Any, switchKeys: Set<String>, otherKeys: Set<String>) -> Bool {
        if switchKeys.contains(key) || key.hasPrefix("vadogram.extra.") {
            return booleanValue(value) != nil
        }
        return otherKeys.contains(key)
    }

    static func migratedBookmarkSwitch(in input: [String: Any]) -> [String: Any] {
        var result = input
        if result[bookmarkMenuKey] == nil, let value = booleanValue(input[oldBookmarkKey]) {
            result[bookmarkMenuKey] = value
        }
        result.removeValue(forKey: oldBookmarkKey)
        return result
    }

    static func cleanedSnapshot(_ input: [String: Any]) -> [String: Any] {
        var result = input
        for key in retiredKeys { result.removeValue(forKey: key) }
        if let ids = input[pins] as? [String] {
            // These three controls now share one schedule screen. Preserve the
            // earliest saved position, and never duplicate the new pin.
            var scheduleSeen = false
            var iconsSeen = Set<String>()
            result[pins] = ids.compactMap { id -> String? in
                if retiredPins.contains(id) { return nil }
                if id == schedulePin || movedSchedulePins.contains(id) {
                    guard !scheduleSeen else { return nil }
                    scheduleSeen = true
                    return schedulePin
                }
                if id.hasPrefix(iconPinPrefix) {
                    let old = String(id.dropFirst(iconPinPrefix.count))
                    let canonical = iconPinAliases[old] ?? old
                    if iconPinIDs.contains(canonical) {
                        guard iconsSeen.insert(canonical).inserted else { return nil }
                        return iconPinPrefix + canonical
                    }
                }
                return id
            }
        }
        if var map = input[labels] as? [String: Any] {
            for id in retiredPins { map.removeValue(forKey: id) }
            if map[schedulePin] == nil, let previous = movedSchedulePins.compactMap({ map[$0] as? [String] }).first {
                let ru = previous.joined(separator: " ").unicodeScalars.contains { (0x0400 ... 0x04ff).contains(Int($0.value)) }
                map[schedulePin] = ru ? ["Расписание", "Невидимка"] : ["Schedule", "Ghost Mode"]
            }
            for id in movedSchedulePins { map.removeValue(forKey: id) }
            for (old, canonical) in iconPinAliases.sorted(by: { $0.key < $1.key }) {
                let oldID = iconPinPrefix + old
                let canonicalID = iconPinPrefix + canonical
                if map[canonicalID] == nil, let previous = map[oldID] {
                    map[canonicalID] = previous
                }
                map.removeValue(forKey: oldID)
            }
            for canonical in iconPinIDs where canonical != "VGOrbBlack" {
                let id = iconPinPrefix + canonical
                if let previous = map[id] as? [String] {
                    map[id] = previous.map {
                        $0.replacingOccurrences(of: "белый фон", with: "чёрный фон")
                            .replacingOccurrences(of: "white background", with: "black background")
                    }
                }
            }
            result[labels] = map
        }
        return result
    }

    public static func migrate(defaults: UserDefaults = .standard) {
        guard defaults.integer(forKey: versionKey) < version else { return }
        if let value = booleanValue(defaults.object(forKey: oldBookmarkKey)) {
            if defaults.object(forKey: bookmarkMenuKey) == nil { defaults.set(value, forKey: bookmarkMenuKey) }
            defaults.removeObject(forKey: oldBookmarkKey)
        }
        for key in retiredKeys { defaults.removeObject(forKey: key) }
        let savedPins: [String: Any] = [pins, labels].reduce(into: [:]) { values, key in
            if let object = defaults.object(forKey: key) { values[key] = object }
        }
        for (key, value) in cleanedSnapshot(savedPins) { defaults.set(value, forKey: key) }

        // Never delete a profile or sweep arbitrary preferences. Only numeric IDs
        // are valid here; preserve everything else, including unknown future data.
        for key in defaults.dictionaryRepresentation().keys where key.hasPrefix("vg.saved.") {
            guard Int64(key.dropFirst("vg.saved.".count)) != nil,
                  let old = defaults.dictionary(forKey: key) else { continue }
            let clean = cleanedSnapshot(old)
            if !NSDictionary(dictionary: old).isEqual(to: clean) { defaults.set(clean, forKey: key) }
        }
        if let undo = defaults.array(forKey: "vg.undo") as? [[String: Any]] {
            let clean = undo.map(cleanedSnapshot)
            if !NSArray(array: undo).isEqual(to: clean) { defaults.set(clean, forKey: "vg.undo") }
        }
        defaults.set(version, forKey: versionKey)
    }
}

// A deep link may reveal its target without silently changing the user's layout.
// Only an explicit tap commits a group's new state.
struct VGRAMFoldState {
    private(set) var saved: Set<String>
    private(set) var hidden: Set<String>

    init(saved: Set<String>) { self.saved = saved; self.hidden = saved }
    mutating func reveal(_ id: String) { hidden.remove(id) }
    mutating func toggle(_ id: String) {
        if hidden.remove(id) != nil {
            saved.remove(id)
        } else {
            hidden.insert(id)
            saved.insert(id)
        }
    }
}
