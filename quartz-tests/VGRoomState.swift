import Foundation

/// A snapshot is self-contained, so skipping intermediate edits or joining late is safe.
/// Telegram document ids survive forwarding. Message ids in private chats do not.
struct VGRoomState: Equatable {
    static let prefix = "VGRAM · "
    static let maxQueue = 12
    static var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }

    let room: UUID
    let video: Bool
    var stamp: Int64
    var author: Int64
    var playing: Bool
    var offset: Int64
    var files: [Int64]

    init(file: Int64, video: Bool, author: Int64, now: Int64 = VGRoomState.now) {
        self.room = UUID()
        self.video = video
        self.stamp = now
        self.author = author
        self.playing = false
        self.offset = 0
        self.files = [file]
    }

    func text(ru: Bool) -> String {
        let title = video ? (ru ? "Смотрим вместе" : "Watch together") : (ru ? "Слушаем вместе" : "Listen together")
        let status = playing ? (ru ? "Играет" : "Playing") : (ru ? "Пауза" : "Paused")
        let hint = ru ? "Зажми сообщение и выбери «Присоединиться»" : "Hold this message and choose Join"
        let ids = files.map { String($0) }.joined(separator: ",")
        let token = "VG1 \(room.uuidString) \(video ? 1 : 0) \(stamp) \(playing ? 1 : 0) \(offset) \(ids)"
        return Self.prefix + title + " · " + status + "\n" + hint + "\n" + token
    }

    init?(text: String, author: Int64, now: Int64 = VGRoomState.now) {
        guard text.hasPrefix(Self.prefix), text.utf8.count <= 1024 else { return nil }
        let lines = text.split(separator: "\n")
        guard lines.count == 3 else { return nil }
        let parts = lines[2].split(separator: " ")
        guard parts.count == 7, parts[0] == "VG1", let room = UUID(uuidString: String(parts[1])),
              ["0","1"].contains(parts[2]), ["0","1"].contains(parts[4]),
              let stamp = Int64(parts[3]), stamp > now - 21600000, stamp <= now + 15000,
              let offset = Int64(parts[5]), (0...86400000).contains(offset) else { return nil }
        let raw = parts[6].split(separator: ",", omittingEmptySubsequences: false)
        let files = raw.compactMap { Int64($0) }
        guard (1...Self.maxQueue).contains(files.count), files.count == raw.count,
              !files.contains(0), Set(files).count == files.count else { return nil }
        self.room = room
        self.author = author
        self.video = parts[2] == "1"
        self.stamp = stamp
        self.playing = parts[4] == "1"
        self.offset = offset
        self.files = files
    }

    func supersedes(_ previous: VGRoomState) -> Bool {
        room == previous.room && video == previous.video &&
            (stamp > previous.stamp || (stamp == previous.stamp && author > previous.author))
    }

    func position(at time: Int64 = VGRoomState.now) -> Double {
        Double(offset + (playing ? max(0, time - stamp) : 0)) / 1000.0
    }

    mutating func set(_ play: Bool, seconds: Double, by sender: Int64, at time: Int64 = VGRoomState.now) {
        guard seconds.isFinite else { return }
        offset = Int64(max(0, min(86400, seconds)) * 1000)
        playing = play
        stamp = max(time, stamp + 1)
        author = sender
    }

    @discardableResult mutating func enqueue(_ id: Int64, by sender: Int64, at time: Int64 = VGRoomState.now) -> Bool {
        guard id != 0, id != files.first, files.count < Self.maxQueue || files.contains(id) else { return false }
        files.removeAll { $0 == id }
        files.insert(id, at: 1)
        set(playing, seconds: position(at: time), by: sender, at: time)
        return true
    }

    mutating func advance(by sender: Int64, at time: Int64 = VGRoomState.now) {
        let more = files.count > 1
        if more { files.removeFirst() }
        set(more, seconds: 0, by: sender, at: time)
    }
}
