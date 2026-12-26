import Foundation

@main
struct VGRAMGhostScheduleTests {
    static func main() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(secondsFromGMT: 0)!
        func at(_ day: Int, _ hour: Int, _ minute: Int = 0, _ second: Int = 0) -> Date {
            return utc.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute, second: second))!
        }
        // December 21 2026 is Monday. End is exclusive and selected days use ISO numbering.
        let manual: Set<VGRAMGhostSchedule.Feature> = [.online, .stories]
        let selected: Set<VGRAMGhostSchedule.Feature> = [.typing]
        var schedule = VGRAMGhostSchedule(enabled: true, startMinute: 540, endMinute: 1020, days: [1], features: selected)
        precondition(!schedule.isActive(at: at(21,8,59,59), calendar: utc))
        precondition(schedule.isActive(at: at(21,9), calendar: utc))
        precondition(schedule.isActive(at: at(21,16,59,59), calendar: utc))
        precondition(!schedule.isActive(at: at(21,17), calendar: utc))
        precondition(!schedule.isActive(at: at(22,10), calendar: utc))
        precondition(schedule.nextTransition(after: at(21,8), calendar: utc) == at(21,9))
        precondition(schedule.nextTransition(after: at(21,9), calendar: utc) == at(21,17))
        precondition(schedule.nextTransition(after: at(21,17), calendar: utc) == at(28,9))
        precondition(schedule.effectiveFeatures(manual: manual, at: at(21,10), calendar: utc) == selected)
        precondition(schedule.effectiveFeatures(manual: manual, at: at(21,17), calendar: utc).isEmpty)
        schedule.enabled = false
        precondition(schedule.effectiveFeatures(manual: manual, at: at(21,10), calendar: utc) == manual)
        precondition(schedule.effectiveFeatures(manual: manual, at: at(21,17), calendar: utc) == manual)
        precondition(schedule.nextTransition(after: at(21,10), calendar: utc) == nil)

        schedule = VGRAMGhostSchedule(enabled: true, startMinute: 1320, endMinute: 480, days: [1], features: selected)
        precondition(!schedule.isActive(at: at(21,7), calendar: utc))
        precondition(schedule.isActive(at: at(21,22), calendar: utc))
        precondition(schedule.isActive(at: at(22,0), calendar: utc))
        precondition(schedule.isActive(at: at(22,7,59,59), calendar: utc))
        precondition(!schedule.isActive(at: at(22,8), calendar: utc))
        precondition(!schedule.isActive(at: at(22,22), calendar: utc))
        precondition(schedule.nextTransition(after: at(22,0), calendar: utc) == at(22,8))
        schedule.days = [7]
        precondition(schedule.isActive(at: at(20,22), calendar: utc))
        precondition(schedule.isActive(at: at(21,7), calendar: utc))
        precondition(!schedule.isActive(at: at(21,8), calendar: utc))

        schedule.days = [1]
        schedule.endMinute = schedule.startMinute
        precondition(schedule.isActive(at: at(21,22), calendar: utc))
        precondition(schedule.isActive(at: at(22,21,59), calendar: utc))
        precondition(!schedule.isActive(at: at(22,22), calendar: utc))
        schedule.days = VGRAMGhostSchedule.allDays
        precondition(schedule.isActive(at: at(21,10), calendar: utc))
        precondition(schedule.nextTransition(after: at(21,10), calendar: utc) == nil)
        schedule.days = []
        precondition(!schedule.isActive(at: at(21,22), calendar: utc))
        precondition(schedule.nextTransition(after: at(21,22), calendar: utc) == nil)
        schedule.days = [1]
        schedule.features = []
        precondition(schedule.effectiveFeatures(manual: manual, at: at(21,22), calendar: utc).isEmpty)

        schedule = VGRAMGhostSchedule(enabled: true, startMinute: 1320, endMinute: 480, days: [1], features: selected, pausedUntil: at(22,2))
        precondition(!schedule.isActive(at: at(21,23), calendar: utc))
        precondition(schedule.nextTransition(after: at(21,23), calendar: utc) == at(22,2))
        precondition(schedule.isActive(at: at(22,2), calendar: utc))
        precondition(schedule.nextTransition(after: at(22,2), calendar: utc) == at(22,8))

        // Exact example: Sunday 23:00 to Monday 07:00 follows Sunday's selection.
        let late = VGRAMGhostSchedule(enabled: true, startMinute: 1380, endMinute: 420, days: [7], features: selected)
        precondition(!late.isActive(at: at(20,22,59,59), calendar: utc))
        precondition(late.isActive(at: at(20,23), calendar: utc))
        precondition(late.isActive(at: at(21,6,59,59), calendar: utc))
        precondition(!late.isActive(at: at(21,7), calendar: utc))
        precondition(late.nextTransition(after: at(20,23), calendar: utc) == at(21,7))
        precondition(!late.isActive(at: at(21,23), calendar: utc))

        // Local time changes are evaluated using the caller's current calendar, not UTC.
        var plus3 = utc
        plus3.timeZone = TimeZone(secondsFromGMT: 10800)!
        let localSchedule = VGRAMGhostSchedule(enabled: true, startMinute: 540, endMinute: 600, days: [1], features: selected)
        precondition(localSchedule.isActive(at: at(21,6), calendar: plus3))
        precondition(!localSchedule.isActive(at: at(21,6), calendar: utc))
        // A DST overnight interval uses local days (23 hours on spring transition).
        var eastern = utc
        eastern.timeZone = TimeZone(identifier: "America/New_York")!
        let dst = VGRAMGhostSchedule(enabled: true, startMinute: 1320, endMinute: 480, days: [6], features: selected)
        let beforeSpring = eastern.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 22))!
        let afterSpring = eastern.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 8))!
        precondition(dst.nextTransition(after: beforeSpring, calendar: eastern) == afterSpring)
        precondition(afterSpring.timeIntervalSince(beforeSpring) == 9 * 3600)

        let namespace = "VGRAMGhostScheduleTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: namespace)!
        defer { defaults.removePersistentDomain(forName: namespace) }
        let initial = VGRAMGhostSchedule.load(defaults: defaults, manualFeatures: manual)
        precondition(!initial.enabled && initial.days == VGRAMGhostSchedule.allDays && initial.features == manual)
        precondition(VGRAMGhostSchedule.load(defaults: defaults).features == VGRAMGhostSchedule.allFeatures)
        defaults.set("on", forKey: "vg.schedule")
        defaults.set(1200, forKey: "vg.start")
        defaults.set(360, forKey: "vg.end")
        let legacy = VGRAMGhostSchedule.load(defaults: defaults, manualFeatures: manual)
        precondition(legacy.enabled && legacy.startMinute == 1200 && legacy.endMinute == 360)
        precondition(legacy.days == VGRAMGhostSchedule.allDays && legacy.features == VGRAMGhostSchedule.allFeatures)
        // A new schedule cannot overwrite retained manual settings during a save.
        defaults.set(true, forKey: "ghostOnlineStatus")
        defaults.set(false, forKey: "ghostTyping")
        let custom = VGRAMGhostSchedule(enabled: true, startMinute: 1290, endMinute: 405, days: [2,4,7], features: [.stories], pausedUntil: at(23,2))
        custom.save(defaults: defaults)
        precondition(VGRAMGhostSchedule.load(defaults: UserDefaults(suiteName: namespace)!, manualFeatures: manual) == custom)
        precondition(defaults.bool(forKey: "ghostOnlineStatus") && !defaults.bool(forKey: "ghostTyping"))
        var empty = custom
        empty.days = []
        empty.features = []
        empty.pausedUntil = nil
        empty.save(defaults: defaults)
        precondition(VGRAMGhostSchedule.load(defaults: defaults, manualFeatures: manual) == empty)
        print("Ghost schedule: local days, overnight, equal times, DST, boundaries, precedence, pause and persistence passed")
    }
}
