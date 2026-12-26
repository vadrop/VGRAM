import Foundation
import UIKit
import ActivityKit
import AccountContext
import TelegramCore
import UniversalMediaPlayer

/// Keep the ActivityKit wire schema unchanged so already installed widget
/// extensions understand both fresh and existing activities.
@available(iOS 16.2, *)
struct VGLineAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var title: String
        var line: String
    }
}

/// A signal only: local lyric contents stay in their existing files.
let vgLiveLyricsSourceChanged = Notification.Name("VGRAM.LiveLyricsSourceChanged")

@available(iOS 16.2, *)
private final class VGRAMLiveLyricsPublisher {
    static let shared = VGRAMLiveLyricsPublisher()
    private struct Payload {
        let title: String
        let line: String
        let staleDate: Date?
    }
    private var desired: Payload?
    private var revision = 0
    private var processed = 0
    private var draining = false
    private var activity: Activity<VGLineAttributes>?

    func offer(title: String, line: String, staleDate: Date?) {
        desired = Payload(title: title, line: line, staleDate: staleDate)
        revision &+= 1
        drain()
    }
    func end() {
        desired = nil
        revision &+= 1
        drain()
    }

    // The only writer. If a seek, new track or stop arrives while ActivityKit
    // is updating, send the newest desired state next, never a queued old line.
    private func drain() {
        guard !draining else { return }
        draining = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            while self.processed != self.revision {
                let revision = self.revision
                if let payload = self.desired, ActivityAuthorizationInfo().areActivitiesEnabled {
                    let content = ActivityContent(state: VGLineAttributes.ContentState(title: payload.title, line: payload.line), staleDate: payload.staleDate)
                    let existing = Activity<VGLineAttributes>.activities
                    if let current = existing.first(where: { $0.id == self.activity?.id }) ?? existing.first {
                        self.activity = current
                        await current.update(content)
                        // An older build could have created more than one activity.
                        for duplicate in existing where duplicate.id != current.id {
                            await duplicate.end(nil, dismissalPolicy: .immediate)
                        }
                    } else if UIApplication.shared.applicationState == .active {
                        self.activity = try? Activity.request(attributes: VGLineAttributes(), content: content, pushType: nil)
                    }
                } else {
                    for current in Activity<VGLineAttributes>.activities { await current.end(nil, dismissalPolicy: .immediate) }
                    self.activity = nil
                }
                self.processed = revision
            }
            self.draining = false
        }
    }
}

/// Owned by the actual music player, not the full-screen player's display link.
/// It never fetches/transcribes lyrics: only the user-provided text or already
/// saved timed local material is read, once per track/source revision.
final class VGRAMLiveLyricsRuntime {
    static let shared = VGRAMLiveLyricsRuntime()
    private var owner: UUID?
    private var track: String?
    private var activeSource: VGRAMLiveLyricsSource?
    private var title = ""
    private var fallbackTitle = "Music"
    private var timeline = VGRAMLiveLyricsTimeline(lines: [])
    private var gate = VGRAMLiveLyricsUpdateGate()
    private var sourceRevision = 0
    private var loadedRevision = -1
    private var sourceToken = UUID()
    private var forceNext = false
    private var wasForeground = false
    private var preferenceEnabled = false
    private var sourceObserver: NSObjectProtocol?
    private var foregroundObserver: NSObjectProtocol?
    private var cleanedOrphans = false

    private init() {
        sourceObserver = NotificationCenter.default.addObserver(forName: vgLiveLyricsSourceChanged, object: nil, queue: .main) { [weak self] note in
            guard let self, let change = note.object as? VGRAMLiveLyricsSource,
                  change.affects(self.activeSource) else { return }
            self.sourceRevision &+= 1
        }
        foregroundObserver = NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            self?.forceNext = true
        }
    }

    func cleanupIfIdle() {
        guard !cleanedOrphans else { return }
        cleanedOrphans = true
        if owner == nil { endActivities() }
    }

    private func endActivities() {
        if #available(iOS 16.2, *) { VGRAMLiveLyricsPublisher.shared.end() }
    }

    func end(owner requestedOwner: UUID? = nil) {
        guard requestedOwner == nil || requestedOwner == owner else { return }
        owner = nil
        track = nil
        activeSource = nil
        title = ""
        timeline = VGRAMLiveLyricsTimeline(lines: [])
        sourceToken = UUID()
        loadedRevision = -1
        gate.reset()
        endActivities()
    }

    private func isEnabled() -> Bool {
        let value = UserDefaults.standard.bool(forKey: "vg.island")
        if !value && (preferenceEnabled || owner != nil) { end() }
        preferenceEnabled = value
        return value
    }

    private func loadTimeline(owner: UUID, track: String, fileId: Int64?, accountId: Int64) {
        sourceToken = UUID()
        let token = sourceToken
        loadedRevision = sourceRevision
        timeline = VGRAMLiveLyricsTimeline(lines: [])
        guard let fileId else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let own = VGUserLyrics.load(fileId: fileId)
            let local = (own?.isEmpty == false ? own : nil) ?? VGDownloads.lyrics(fileId: fileId, accountId) ?? []
            // A partially or completely untimed document must not be presented as synchronized.
            let timed = !local.isEmpty && local.allSatisfy { $0.time?.isFinite == true } ? vgWithInterludeDots(local) : []
            let timeline = VGRAMLiveLyricsTimeline(lines: timed.compactMap { line in
                guard let time = line.time else { return nil }
                return .init(start: time, text: line.text)
            })
            DispatchQueue.main.async { [weak self] in
                guard let self, self.owner == owner, self.track == track, self.sourceToken == token else { return }
                self.timeline = timeline
                self.forceNext = true
            }
        }
    }

    func handoff(from previous: UUID, to next: UUID, now: Double) {
        guard owner == previous else { return }
        owner = next
        activeSource = nil
        track = nil
        timeline = VGRAMLiveLyricsTimeline(lines: [])
        sourceToken = UUID()
        gate.reset()
        // Keep the already running Activity across playlist/player replacement,
        // including in the background where iOS won't allow a new request.
        loading(owner: next, fallback: fallbackTitle, now: now)
    }

    func loading(owner requestedOwner: UUID, fallback: String, now: Double) {
        guard isEnabled(), owner == requestedOwner else { return }
        if track != "loading" {
            track = "loading"
            activeSource = nil
            title = fallback
            timeline = VGRAMLiveLyricsTimeline(lines: [])
            sourceToken = UUID()
        }
        publish(track: "loading", title: fallback, line: "", phase: "loading", seekId: 0, nextBoundary: nil, rate: 1, position: 0, duration: 0, now: now, playing: false)
    }

    func update(owner requestedOwner: UUID, accountId: Int64, fileId: Int64?, title rawTitle: String, fallback: String, status: MediaPlayerStatus, now: Double) {
        guard isEnabled() else { return }
        let phase: String
        let playing: Bool
        switch status.status {
        case .playing: phase = "playing"; playing = true
        case .paused: phase = "paused"; playing = false
        case .buffering: phase = "buffering"; playing = false
        }
        // Don't launch an island for a never-played, paused player. An already
        // shown activity can show the track title while paused or buffering.
        if owner != requestedOwner {
            guard playing else { return }
            owner = requestedOwner
            track = nil
            gate.reset()
        }
        fallbackTitle = fallback
        let cleanTitle = VGRAMLiveLyricsTimeline.clean(rawTitle, limit: 120)
        let display = cleanTitle.isEmpty ? fallback : cleanTitle
        activeSource = fileId.map { VGRAMLiveLyricsSource(fileId: $0, accountId: accountId) }
        let key = "\(accountId):\(fileId.map { String($0) } ?? display)"
        if track != key || loadedRevision != sourceRevision {
            track = key
            title = display
            loadTimeline(owner: requestedOwner, track: key, fileId: fileId, accountId: accountId)
        }
        if title != display { title = display; forceNext = true }
        guard let position = VGRAMLiveLyricsClock.position(timestamp: status.timestamp, generation: status.generationTimestamp, rate: status.baseRate, playing: playing, duration: status.duration, now: now) else {
            publish(track: key, title: display, line: "", phase: "loading", seekId: status.seekId, nextBoundary: nil, rate: 1, position: 0, duration: 0, now: now, playing: false)
            return
        }
        let offset = fileId.map { UserDefaults.standard.double(forKey: "vadogram.lyricsOffset.\($0)") } ?? 0
        let frame = timeline.frame(at: position, offset: offset)
        // Pausing, buffering and seeking before the first line never leave the
        // previous lyric frozen: the widget shows useful track fallback instead.
        let rate = status.baseRate.isFinite && status.baseRate > 0 ? status.baseRate : 1
        publish(track: key, title: display, line: playing ? frame.line : "", phase: phase, seekId: status.seekId, nextBoundary: playing ? frame.nextBoundary : nil, rate: rate, position: position, duration: status.duration, now: now, playing: playing)
    }

    /// The open lyrics screen can contribute its already-prepared timestamped
    /// local snapshot (e.g. the current user's manual timing), never a fetch.
    /// Reject a stale screen or asynchronous result from a different song/account.
    func prepared(accountId: Int64, fileId: Int64, lines: [VGLyricsLine]) {
        guard UserDefaults.standard.bool(forKey: "vg.island"), owner != nil, track == "\(accountId):\(fileId)" else { return }
        sourceToken = UUID()
        loadedRevision = sourceRevision
        let timed = !lines.isEmpty && lines.allSatisfy { $0.time?.isFinite == true } ? lines : []
        timeline = VGRAMLiveLyricsTimeline(lines: timed.compactMap { line in
            guard let time = line.time else { return nil }
            return .init(start: time, text: line.text)
        })
        forceNext = true
    }

    private func publish(track: String, title: String, line: String, phase: String, seekId: Int, nextBoundary: Double?, rate: Double, position: Double, duration: Double, now: Double, playing: Bool) {
        guard #available(iOS 16.2, *) else { return }
        let active = UIApplication.shared.applicationState == .active
        let force = forceNext || (active && !wasForeground)
        forceNext = false
        wasForeground = active
        let state = VGRAMLiveLyricsUpdateGate.Snapshot(track: track, title: title, line: line, phase: phase, seekId: seekId, timingBoundary: nextBoundary, rate: rate)
        guard gate.shouldPublish(state, now: now, force: force) else { return }
        // Long lines don't become stale after an arbitrary twelve seconds. If
        // iOS suspends the app before the next boundary, stale widget UI falls
        // back to the track title until updates become possible again.
        let expiry: Date? = playing ? Date().addingTimeInterval(VGRAMLiveLyricsTimeline.staleInterval(position: position, nextBoundary: nextBoundary, duration: duration, rate: rate)) : Date().addingTimeInterval(180)
        VGRAMLiveLyricsPublisher.shared.offer(title: title, line: line, staleDate: expiry)
    }
}

func vgStopLyricsActivity(owner: UUID? = nil) {
    if Thread.isMainThread { VGRAMLiveLyricsRuntime.shared.end(owner: owner) }
    else { DispatchQueue.main.async { VGRAMLiveLyricsRuntime.shared.end(owner: owner) } }
}
