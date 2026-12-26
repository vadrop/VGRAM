import Foundation

/// Per-account, per-resolved-channel cursor. First successful observation quietly
/// establishes a baseline. Only a strictly newer actual message ID raises a notice.
struct VGChannelNewsState: Codable, Equatable {
    var channel: Int64
    var latest: Int32
    var pending: Int32?

    static func observed(previous: VGChannelNewsState?, channel: Int64, latest: Int32) -> VGChannelNewsState? {
        guard latest > 0 else { return previous }
        guard var previous, previous.channel == channel else {
            return VGChannelNewsState(channel: channel, latest: latest, pending: nil)
        }
        if latest > previous.latest {
            previous.latest = latest
            previous.pending = latest
        }
        return previous
    }

    mutating func dismiss(channel: Int64, message: Int32) {
        if self.channel == channel && pending == message { pending = nil }
    }

    static func preferenceKey(account: Int64) -> String { "vg.channelNews.cursor.\(account)" }

    static func load(account: Int64, defaults: UserDefaults = .standard) -> VGChannelNewsState? {
        guard let data = defaults.data(forKey: preferenceKey(account: account)) else { return nil }
        return try? PropertyListDecoder().decode(Self.self, from: data)
    }

    func save(account: Int64, defaults: UserDefaults = .standard) {
        if let data = try? PropertyListEncoder().encode(self) {
            defaults.set(data, forKey: Self.preferenceKey(account: account))
        }
    }
}
