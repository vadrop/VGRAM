import Foundation

/// An invalidation never contains any words. An unscoped change is the existing
/// user-authored text stored for a file; downloads belong to one account only.
struct VGRAMLiveLyricsSource: Equatable {
    let fileId: Int64
    let accountId: Int64?

    func affects(_ active: VGRAMLiveLyricsSource?) -> Bool {
        guard let active, fileId == active.fileId else { return false }
        return accountId == nil || accountId == active.accountId
    }
}


/// Uses the player's monotonic render-time anchor, not wall-clock elapsed time.
struct VGRAMLiveLyricsClock {
    static func position(timestamp: Double, generation: Double, rate: Double, playing: Bool, duration: Double, now: Double) -> Double? {
        guard timestamp.isFinite else { return nil }
        var value = timestamp
        if playing, generation.isFinite, generation > 0, now.isFinite, rate.isFinite, rate > 0 {
            value += max(0, now - generation) * rate
        }
        guard value.isFinite else { return nil }
        return max(0, duration.isFinite && duration > 0 ? min(duration, value) : value)
    }
}

struct VGRAMLiveLyricsTimeline {
    struct Line: Equatable {
        let start: Double
        let text: String
    }
    struct Frame: Equatable {
        /// Empty text deliberately means track-title fallback (intro, gap or no lyrics).
        let line: String
        let nextBoundary: Double?
    }
    let lines: [Line]

    init(lines: [Line]) {
        self.lines = lines.enumerated().filter { $0.element.start.isFinite }.sorted {
            $0.element.start == $1.element.start ? $0.offset < $1.offset : $0.element.start < $1.element.start
        }.map { Line(start: $0.element.start, text: Self.clean($0.element.text, limit: 220)) }
    }

    static func clean(_ text: String, limit: Int) -> String {
        var result = String(text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ").prefix(max(0, limit)))
        if result == "•••" || result == "♪" || result == "…" { return "" }
        while result.utf16.count > limit && !result.isEmpty { result.removeLast() }
        return result
    }

    func frame(at position: Double, offset: Double) -> Frame {
        guard position.isFinite else { return Frame(line: "", nextBoundary: nil) }
        let shift = offset.isFinite ? offset : 0
        let elapsed = position - shift
        var low = 0, high = lines.count
        while low < high {
            let middle = low + (high - low) / 2
            if lines[middle].start <= elapsed { low = middle + 1 } else { high = middle }
        }
        let line = low == 0 ? "" : lines[low - 1].text
        let next = low < lines.count ? lines[low].start + shift : nil
        return Frame(line: line, nextBoundary: next)
    }

    static func staleInterval(position: Double, nextBoundary: Double?, duration: Double, rate: Double) -> Double {
        let end = nextBoundary ?? (duration.isFinite && duration > position ? duration : position + 30)
        let speed = rate.isFinite && rate > 0 ? rate : 1
        return min(600, max(5, (end - position) / speed + 4))
    }
}

/// Suppress repeated display-link/status updates. Track, seek, phase and app
/// foreground transitions are urgent; ordinary very short lines are coalesced.
struct VGRAMLiveLyricsUpdateGate {
    struct Snapshot: Equatable {
        let track: String
        let title: String
        let line: String
        let phase: String
        let seekId: Int
        let timingBoundary: Double?
        let rate: Double
    }
    private var previous: Snapshot?
    private var sentAt = -Double.infinity

    mutating func reset() { previous = nil; sentAt = -Double.infinity }

    mutating func shouldPublish(_ value: Snapshot, now: Double, force: Bool = false) -> Bool {
        guard now.isFinite else { return false }
        let urgent = force || previous?.track != value.track || previous?.phase != value.phase || previous?.seekId != value.seekId || previous?.rate != value.rate
        if !urgent {
            guard previous != value, now - sentAt >= 0.75 else { return false }
        }
        previous = value
        sentAt = now
        return true
    }
}
