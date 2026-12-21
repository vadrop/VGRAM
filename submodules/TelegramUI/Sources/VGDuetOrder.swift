import Foundation

// The two sides allocate disjoint track numbers. A range is a playlist, so even
// a long playlist fits in a single editable Telegram status. Inserting a song
// splits a range without mutating anyone's saved playlist.
struct VGDuetOrder: Equatable {
    struct Part: Equatable {
        let first: Int
        let last: Int
        let name: String
        var group: Int
        init(first: Int, last: Int, name: String, group: Int? = nil) {
            self.first = first
            self.last = last
            self.name = name
            self.group = group ?? first
        }
        var size: Int { last - first + 1 }
        var label: String {
            let base = first > 0 ? "A" : "B"
            let range = base + String(abs(first)) + (first == last ? "" : "–" + String(abs(last)))
            return group == first ? range : range + "/" + String(group)
        }
    }
    static let maxParts = 30
    static func clean(_ value: String, _ limit: Int = 24) -> String {
        let s = value.components(separatedBy: .controlCharacters).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        var result = ""
        for c in s {
            if result.utf16.count + String(c).utf16.count > limit { break }
            result.append(c)
        }
        return result.isEmpty ? "Music" : result
    }
    var parts: [Part] = []
    var current: Int? { parts.first?.first }
    var count: Int { parts.reduce(0) { $0 + $1.size } }
    var keys: [Int] { parts.flatMap { Array($0.first ... $0.last) } }
    var text: String { parts.map { $0.label + " · " + $0.name }.joined(separator: "\n") }
    init() {}
    init?(_ lines: [String]) {
        guard !lines.isEmpty, lines.count <= Self.maxParts else { return nil }
        for line in lines {
            guard let marker = line.range(of: " · ") else { return nil }
            let label = line[..<marker.lowerBound]
            guard label.first == "A" || label.first == "B" else { return nil }
            let fields = label.dropFirst().split(separator: "/", omittingEmptySubsequences:false)
            guard fields.count <= 2 else { return nil }
            let ids = fields[0].split(separator: "–")
            guard (1...2).contains(ids.count), let a = Int(ids[0]), let b = Int(ids[ids.count-1]),
                  (1...1000000).contains(a), (1...1000000).contains(b) else { return nil }
            let sign = label.first == "A" ? 1 : -1
            guard let group = fields.count == 2 ? Int(fields[1]) : Optional(a * sign),
                  group != 0, (-1000000...1000000).contains(group) else { return nil }
            let p = Part(first: a * sign, last: b * sign, name: Self.clean(String(line[marker.upperBound...])), group: group)
            guard p.size > 0, p.label == label, count + p.size <= 5000,
                  !parts.contains(where: { $0.first <= p.last && $0.last >= p.first }) else { return nil }
            parts.append(p)
        }
    }
    mutating func remove(_ key: Int) {
        guard let i = parts.firstIndex(where: { ($0.first ... $0.last).contains(key) }) else { return }
        let p = parts[i]
        if p.first < key && key < p.last && parts.count >= Self.maxParts { return }
        parts.remove(at:i)
        if key < p.last { parts.insert(Part(first:key+1,last:p.last,name:p.name,group:p.group),at:i) }
        if key > p.first { parts.insert(Part(first:p.first,last:key-1,name:p.name,group:p.group),at:i) }
    }
    enum Placement { case now, next, afterPlaylist, end }
    mutating func insert(_ part: Part, _ place: Placement) -> Bool {
        guard part.size > 0, count + part.size <= 5000 else { return false }
        var items = parts
        switch place {
        case .end: items.append(part)
        case .now: items.insert(part, at:0)
        case .afterPlaylist:
            let group = items.first?.group
            let last = items.lastIndex { $0.group == group } ?? -1
            items.insert(part, at:last+1)
        case .next:
            if let p = items.first, p.size > 1 {
                items[0] = Part(first:p.first,last:p.first,name:p.name,group:p.group)
                items.insert(Part(first:p.first+1,last:p.last,name:p.name,group:p.group), at:1)
            }
            var next = part
            if let group = items.first?.group { next.group = group }
            items.insert(next, at:min(1,items.count))
        }
        guard items.count <= Self.maxParts else { return false }
        parts = items
        return true
    }
}

struct VGDuetState {
    static let prefix = "VGRAM · "
    static let invite = "Слушать вместе №"
    static let accepted = "Вместе №"
    static let ended = "Сеанс завершён №"
    static let declined = "Приглашение отклонено №"
    static var now: Int64 { Int64(Date().timeIntervalSince1970 * 1000) }
    let code: String
    var order = VGDuetOrder()
    var stamp: Int64 = 0
    var playing = false
    var offset: Int64 = 0
    var authorA = true
    var position: Double { Double(offset + (playing ? max(0,Self.now-stamp) : 0))/1000 }
    mutating func set(_ play: Bool, at seconds: Double, host: Bool) {
        stamp = max(stamp+1,Self.now)
        authorA = host
        playing = play
        offset = Int64(min(86400,max(0,seconds.isFinite ? seconds : 0))*1000)
    }
    init(code: String) { self.code = code }
    static func clock(_ value: Int64) -> String {
        String(format:"%02d:%02d.%03d",Int(value/60000),Int(value/1000%60),Int(value%1000))
    }
    private static func date(_ value: Int64) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from:Date(timeIntervalSince1970:Double(value)/1000))
    }
    func status(_ names: [Int:String]) -> String {
        let label = playing ? "Играет" : "Пауза"
        let title = order.current.flatMap { names[$0] } ?? order.parts.first?.name ?? "Музыка"
        var lines = [Self.prefix+Self.accepted+code, label+" · "+VGDuetOrder.clean(title,64), Self.clock(offset)+" · "+Self.date(stamp), order.text]
        for id in order.keys.prefix(8) {
            if let name = names[id] { lines.append("♪ \(id) · " + VGDuetOrder.clean(name,64)) }
        }
        return lines.joined(separator:"\n")
    }
    init?(text: String, code: String, fromHost: Bool, names: inout [Int:String]) {
        guard text.utf16.count <= 4096, text.hasPrefix(Self.prefix+Self.accepted+code+"\n") else { return nil }
        let lines = text.components(separatedBy:"\n")
        guard lines.count >= 4 else { return nil }
        let fields = [lines[1].components(separatedBy:" · ")[0]] + lines[2].components(separatedBy:" · ")
        guard fields.count == 3, ["Играет","Пауза"].contains(fields[0]) else { return nil }
        let clock = fields[1].split(whereSeparator: { $0 == ":" || $0 == "." })
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        guard clock.count == 3, let mins = Int64(clock[0]), let sec = Int64(clock[1]), let ms = Int64(clock[2]),
              (0...1440).contains(mins), (0...59).contains(sec), (0...999).contains(ms),
              let date = formatter.date(from:fields[2]) else { return nil }
        let time = Int64((date.timeIntervalSince1970 * 1000).rounded())
        guard time > Self.now-21600000, time < Self.now+15000,
              let queue = VGDuetOrder(Array(lines.dropFirst(3).prefix { !$0.hasPrefix("♪ ") })) else { return nil }
        self.init(code:code)
        order = queue
        stamp = time
        offset = mins*60000+sec*1000+ms
        playing = fields[0] == "Играет"
        authorA = fromHost
        for line in lines.suffix(8) where line.hasPrefix("♪ ") {
            guard let separator = line.range(of:" · "), let id = Int(line[..<separator.lowerBound].dropFirst(2)),
                  (id > 0) == fromHost, queue.keys.prefix(8).contains(id) else { continue }
            names[id] = VGDuetOrder.clean(String(line[separator.upperBound...]),64)
        }
    }
}
