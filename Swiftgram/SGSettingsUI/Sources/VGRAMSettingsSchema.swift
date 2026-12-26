import Foundation

/// A migration is an explicit list of removals, not a reset to factory defaults.
/// Retire only known obsolete settings. Keep moved controls reachable by migrating their pin IDs.
public enum VGRAMSettingsSchema {
    private static let version = 2
    private static let versionKey = "vg.settingsSchema.version"
    private static let retiredKeys = [
        "vg.material", "vg.quartz", "vg.quartz.power",
        "vadogram.updateLastCheck", "vadogram.updateLatestBuild", "vadogram.updateLatestURL",
        "vadogram.whatsNew.lastBuild" // retired automatic startup changelog
    ]
    private static let retiredPins: Set<String> = [
        "theme/0/checkmark.circle.fill", // obsolete manual Apply
        "theme/0/vg.quartz", "theme/0/vg.quartz.power", "theme/0/neon" // retired finish controls
    ]
    private static let schedulePin = "pin/ghost/schedule"
    private static let movedSchedulePins = ["theme/2/vg.schedule", "theme/2/vg.start", "theme/2/vg.end"]
    private static let pins = "vadogram.quickPins"
    private static let labels = "vadogram.quickPinLabels"

    static func cleanedSnapshot(_ input: [String: Any]) -> [String: Any] {
        var result = input
        for key in retiredKeys { result.removeValue(forKey: key) }
        if let ids = input[pins] as? [String] {
            // These three controls now share one schedule screen. Preserve the
            // earliest saved position, and never duplicate the new pin.
            var scheduleSeen = false
            result[pins] = ids.compactMap { id -> String? in
                if retiredPins.contains(id) { return nil }
                if id == schedulePin || movedSchedulePins.contains(id) {
                    guard !scheduleSeen else { return nil }
                    scheduleSeen = true
                    return schedulePin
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
            result[labels] = map
        }
        return result
    }

    public static func migrate(defaults: UserDefaults = .standard) {
        guard defaults.integer(forKey: versionKey) < version else { return }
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
