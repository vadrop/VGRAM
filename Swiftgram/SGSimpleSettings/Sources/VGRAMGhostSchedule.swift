import Foundation

/// A local, recurring schedule. ISO weekdays: Monday = 1, Sunday = 7.
/// The overnight portion belongs to the day the interval started. Equal start
/// and end mean one complete local day from the selected start time.
public struct VGRAMGhostSchedule: Equatable {
    public enum Feature: String, CaseIterable, Hashable {
        case readReceipts, typing, online, stories
    }

    public static let allDays: Set<Int> = Set(1...7)
    public static let allFeatures: Set<Feature> = Set(Feature.allCases)
    public static let preferenceKeys = ["vg.schedule", "vg.start", "vg.end", "vg.scheduleDays", "vg.scheduleFeatures"]
    public static let didChange = Notification.Name("VGRAM.GhostSchedule.didChange")

    public var enabled: Bool
    public var startMinute: Int
    public var endMinute: Int
    public var days: Set<Int>
    public var features: Set<Feature>
    /// Compatibility with the old temporary pause. Editing the schedule clears it.
    public var pausedUntil: Date?

    public init(enabled: Bool = false, startMinute: Int = 1320, endMinute: Int = 480, days: Set<Int> = VGRAMGhostSchedule.allDays, features: Set<Feature> = VGRAMGhostSchedule.allFeatures, pausedUntil: Date? = nil) {
        self.enabled = enabled
        self.startMinute = min(1439, max(0, startMinute))
        self.endMinute = min(1439, max(0, endMinute))
        self.days = days.intersection(Self.allDays)
        self.features = features
        self.pausedUntil = pausedUntil
    }

    public static func load(defaults: UserDefaults = .standard, manualFeatures: Set<Feature> = []) -> Self {
        let enabled = defaults.string(forKey: "vg.schedule") == "on"
        // An existing enabled daily schedule used the four standard features.
        // For a new schedule use the owner's nonempty configured manual subset.
        let fallback = enabled || manualFeatures.isEmpty ? Self.allFeatures : manualFeatures
        let features = defaults.stringArray(forKey: "vg.scheduleFeatures").map { Set($0.compactMap(Feature.init(rawValue:))) } ?? fallback
        let days = (defaults.array(forKey: "vg.scheduleDays") as? [Int]).map { Set<Int>($0) } ?? Self.allDays
        let pause = defaults.double(forKey: "vg.pauseUntil")
        return Self(enabled: enabled, startMinute: defaults.object(forKey: "vg.start") as? Int ?? 1320, endMinute: defaults.object(forKey: "vg.end") as? Int ?? 480, days: days, features: features, pausedUntil: pause.isFinite && pause > 0 ? Date(timeIntervalSince1970: pause) : nil)
    }

    /// Only saves schedule preferences. The four manual flags are not written.
    public func save(defaults: UserDefaults = .standard) {
        defaults.set(min(1439, max(0, startMinute)), forKey: "vg.start")
        defaults.set(min(1439, max(0, endMinute)), forKey: "vg.end")
        defaults.set(days.intersection(Self.allDays).sorted(), forKey: "vg.scheduleDays")
        defaults.set(features.map(\.rawValue).sorted(), forKey: "vg.scheduleFeatures")
        if let pausedUntil, pausedUntil.timeIntervalSince1970.isFinite {
            defaults.set(pausedUntil.timeIntervalSince1970, forKey: "vg.pauseUntil")
        } else {
            defaults.removeObject(forKey: "vg.pauseUntil")
        }
        defaults.set(enabled ? "on" : "off", forKey: "vg.schedule")
    }

    private func interval(starting day: Date, calendar: Calendar) -> DateInterval? {
        let weekday = calendar.component(.weekday, from: day)
        let iso = (weekday + 5) % 7 + 1
        guard days.contains(iso) else { return nil }
        let start = min(1439, max(0, startMinute))
        let end = min(1439, max(0, endMinute))
        // Calendar's first occurrence resolves a repeated DST hour; the next valid
        // local time resolves a missing hour. No fixed 24-hour arithmetic.
        guard let first = calendar.date(bySettingHour: start / 60, minute: start % 60, second: 0, of: day, matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward),
              let endDay = start < end ? Optional(day) : calendar.date(byAdding: .day, value: 1, to: day),
              let last = calendar.date(bySettingHour: end / 60, minute: end % 60, second: 0, of: endDay, matchingPolicy: .nextTime, repeatedTimePolicy: .first, direction: .forward),
              first < last else { return nil }
        return DateInterval(start: first, end: last)
    }

    public func isActive(at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard enabled, !days.isEmpty, pausedUntil.map({ date >= $0 }) ?? true else { return false }
        let today = calendar.startOfDay(for: date)
        for offset in [-1, 0] {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today), let interval = self.interval(starting: day, calendar: calendar) else { continue }
            // Explicit half-open interval: at the end minute, the mode is off.
            if interval.start <= date && date < interval.end { return true }
        }
        return false
    }

    public func effectiveFeatures(manual: Set<Feature>, at date: Date = Date(), calendar: Calendar = .current) -> Set<Feature> {
        return enabled ? (isActive(at: date, calendar: calendar) ? features : []) : manual
    }

    /// First change of the active-window state, skipping touching 24-hour intervals.
    /// A week plus one day covers every selected day, including overnight endings.
    public func nextTransition(after date: Date = Date(), calendar: Calendar = .current) -> Date? {
        guard enabled, !days.isEmpty else { return nil }
        let startSearch = max(date, pausedUntil ?? date)
        let today = calendar.startOfDay(for: startSearch)
        var candidates: [Date] = []
        if let pausedUntil, pausedUntil > date { candidates.append(pausedUntil) }
        for offset in -1...8 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today), let interval = self.interval(starting: day, calendar: calendar) else { continue }
            candidates.append(interval.start)
            candidates.append(interval.end)
        }
        return candidates.sorted().first { boundary in
            boundary > date && isActive(at: boundary.addingTimeInterval(-0.001), calendar: calendar) != isActive(at: boundary, calendar: calendar)
        }
    }
}
