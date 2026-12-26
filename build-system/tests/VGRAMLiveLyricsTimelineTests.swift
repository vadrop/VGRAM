import Foundation

@main
struct VGRAMLiveLyricsTimelineTests {
    static func main() {
        let active = VGRAMLiveLyricsSource(fileId: 42, accountId: 1)
        precondition(VGRAMLiveLyricsSource(fileId: 42, accountId: 1).affects(active))
        precondition(!VGRAMLiveLyricsSource(fileId: 42, accountId: 2).affects(active))
        precondition(!VGRAMLiveLyricsSource(fileId: 7, accountId: 1).affects(active))
        precondition(VGRAMLiveLyricsSource(fileId: 42, accountId: nil).affects(active))
        precondition(!VGRAMLiveLyricsSource(fileId: 7, accountId: nil).affects(active))
        precondition(!active.affects(nil))
        let center = NotificationCenter()
        let name = Notification.Name("fixture.source")
        let observer = center.addObserver(forName: name, object: nil, queue: nil) { note in
            precondition((note.object as? VGRAMLiveLyricsSource) == active)
        }
        center.post(name: name, object: active)
        center.removeObserver(observer)
        let clock = VGRAMLiveLyricsClock.self
        precondition(clock.position(timestamp: 10, generation: 100, rate: 1.5, playing: true, duration: 60, now: 102) == 13)
        precondition(clock.position(timestamp: 10, generation: 100, rate: 1.5, playing: false, duration: 60, now: 102) == 10)
        precondition(clock.position(timestamp: 58, generation: 100, rate: 2, playing: true, duration: 60, now: 103) == 60)
        precondition(clock.position(timestamp: 4, generation: 110, rate: 1, playing: true, duration: 60, now: 100) == 4)
        precondition(clock.position(timestamp: .nan, generation: 100, rate: 1, playing: true, duration: 60, now: 101) == nil)
        let timeline = VGRAMLiveLyricsTimeline(lines: [
            .init(start: 40, text: "Gamma"),
            .init(start: 12, text: "Alpha"),
            .init(start: 18, text: "•••"),
            .init(start: 30, text: "Beta"),
            .init(start: .nan, text: "Invalid"),
            .init(start: 40, text: "Gamma revised")
        ])
        precondition(timeline.frame(at: 5, offset: 0) == .init(line: "", nextBoundary: 12))
        precondition(timeline.frame(at: 12, offset: 0).line == "Alpha")
        precondition(timeline.frame(at: 18, offset: 0).line.isEmpty)
        precondition(timeline.frame(at: 39, offset: 0).line == "Beta")
        precondition(timeline.frame(at: 40, offset: 0).line == "Gamma revised")
        // Seek backwards, and positive manual offset delays the onset.
        precondition(timeline.frame(at: 13, offset: 2).line.isEmpty)
        precondition(timeline.frame(at: 14, offset: 2) == .init(line: "Alpha", nextBoundary: 20))
        precondition(timeline.frame(at: 11, offset: -2).line == "Alpha")
        precondition(timeline.frame(at: 14, offset: 0).line == "Alpha")
        precondition(VGRAMLiveLyricsTimeline(lines: []).frame(at: 50, offset: 0).line.isEmpty)
        precondition(VGRAMLiveLyricsTimeline.staleInterval(position: 12, nextBoundary: 32, duration: 90, rate: 1) == 24)
        precondition(VGRAMLiveLyricsTimeline.staleInterval(position: 12, nextBoundary: 32, duration: 90, rate: 2) == 14)
        precondition(VGRAMLiveLyricsTimeline.clean("  a  b\n c  ", limit: 20) == "a b c")
        precondition(VGRAMLiveLyricsTimeline.clean(String(repeating:"👨‍👩‍👧‍👦",count:100), limit:120).utf16.count <= 120)
        var gate = VGRAMLiveLyricsUpdateGate()
        func sample(track: String = "A", line: String = "X", phase: String = "playing", seek: Int = 1, rate: Double = 1) -> VGRAMLiveLyricsUpdateGate.Snapshot {
            return .init(track: track, title: "Test track", line: line, phase: phase, seekId: seek, timingBoundary: 20, rate: rate)
        }
        precondition(gate.shouldPublish(sample(), now: 1))
        precondition(!gate.shouldPublish(sample(), now: 2))
        precondition(!gate.shouldPublish(sample(line:"Y"), now: 1.2))
        precondition(gate.shouldPublish(sample(line:"Y"), now: 2))
        precondition(gate.shouldPublish(sample(line:"",phase:"paused"), now: 2.1))
        precondition(!gate.shouldPublish(sample(line:"",phase:"paused"), now: 3))
        precondition(gate.shouldPublish(sample(line:"X",seek:2), now: 3.1))
        precondition(gate.shouldPublish(sample(track:"B"), now: 3.2))
        precondition(gate.shouldPublish(sample(track:"B"), now: 3.3, force:true))
        precondition(gate.shouldPublish(sample(track:"B",rate:1.25), now: 3.4))
        gate.reset()
        precondition(gate.shouldPublish(sample(), now: 4))
        print("Live lyrics: actual playback clock, seek/rate, track/intro/gap fallback, stale deadline and dedup passed")
    }
}
