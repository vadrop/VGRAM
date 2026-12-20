import Foundation

public struct AyuGramBioNowPlayingConfig: Codable, Equatable {
    public static let defaultTemplate = "{artist} — {track}"
    public static let timeoutChoices: [Int32] = [0, 5, 10, 15, 30, 60]

    public var enabled = false
    public var appleMusic = false
    public var template = AyuGramBioNowPlayingConfig.defaultTemplate
    public var timeoutMinutes: Int32 = 0
    public var originalBio: String?
    public var appliedBio: String?

    public init() {}

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let defaults = AyuGramBioNowPlayingConfig()
        self.enabled = try container.decodeIfPresent(Bool.self, forKey: .enabled) ?? defaults.enabled
        self.appleMusic = try container.decodeIfPresent(Bool.self, forKey: .appleMusic) ?? false
        self.template = try container.decodeIfPresent(String.self, forKey: .template) ?? defaults.template
        self.timeoutMinutes = try container.decodeIfPresent(Int32.self, forKey: .timeoutMinutes) ?? defaults.timeoutMinutes
        self.originalBio = try container.decodeIfPresent(String.self, forKey: .originalBio)
        self.appliedBio = try container.decodeIfPresent(String.self, forKey: .appliedBio)
    }

    public var effectiveTemplate: String {
        let trimmed = self.template.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? AyuGramBioNowPlayingConfig.defaultTemplate : trimmed
    }
}

public struct AyuGramBioNowPlayingTrack: Equatable {
    public let title: String
    public let artist: String

    public init(title: String, artist: String) {
        self.title = title
        self.artist = artist
    }
}

public enum AyuGramBioNowPlayingRender {
    private static let separators = [" — ", " – ", " - ", " · ", " | ", ": ", ", ", " by ", " от "]

    public static func length(_ text: String) -> Int {
        return text.utf16.count
    }

    public static func fill(_ template: String, title: String, artist: String) -> String {
        return tidy(template.replacingOccurrences(of: "{artist}", with: artist).replacingOccurrences(of: "{track}", with: title))
    }

    public static func withoutArtist(_ template: String) -> String {
        var result = template
        for separator in separators {
            result = result.replacingOccurrences(of: "{artist}" + separator, with: "")
            result = result.replacingOccurrences(of: separator + "{artist}", with: "")
        }
        return result.replacingOccurrences(of: "{artist}", with: "")
    }

    public static func render(template: String, track: AyuGramBioNowPlayingTrack, limit: Int) -> String {
        let limit = max(1, limit)
        let title = tidy(track.title)
        let artist = tidy(track.artist)
        if !artist.isEmpty {
            let full = fill(template, title: title, artist: artist)
            if length(full) <= limit {
                return full
            }
        }
        let short = withoutArtist(template)
        let compact = fill(short, title: title, artist: "")
        if length(compact) <= limit {
            return compact
        }
        if short.contains("{track}") {
            let overhead = length(fill(short.replacingOccurrences(of: "{track}", with: "\u{1}"), title: "", artist: "")) - 1
            let budget = limit - overhead - 1
            if budget >= 1 {
                let cut = prefix(title, budget: budget).trimmingCharacters(in: .whitespaces)
                let candidate = fill(short, title: cut + "…", artist: "")
                if length(candidate) <= limit {
                    return candidate
                }
            }
        }
        return prefix(compact, budget: limit - 1).trimmingCharacters(in: .whitespaces) + "…"
    }

    public static func prefix(_ text: String, budget: Int) -> String {
        var result = ""
        var used = 0
        for character in text {
            let size = String(character).utf16.count
            if used + size > budget {
                break
            }
            result.append(character)
            used += size
        }
        return result
    }

    private static func tidy(_ text: String) -> String {
        var result = text.replacingOccurrences(of: "\n", with: " ")
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public final class AyuGramBioNowPlayingStore {
    public static let shared = AyuGramBioNowPlayingStore()
    public static let didChange = Notification.Name("AyuGram.BioNowPlaying.didChange")
    public static let trackDidChange = Notification.Name("AyuGram.BioNowPlaying.trackDidChange")

    private let defaults = UserDefaults.standard
    private let lock = NSLock()
    private var cache: [Int64: AyuGramBioNowPlayingConfig] = [:]
    private var tracks: [Int64: AyuGramBioNowPlayingTrack] = [:]

    private init() {}

    private func key(_ accountId: Int64) -> String {
        return "AyuGramBioNowPlaying." + String(accountId)
    }

    public func config(accountId: Int64) -> AyuGramBioNowPlayingConfig {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.read(accountId: accountId)
    }

    private func read(accountId: Int64) -> AyuGramBioNowPlayingConfig {
        if let cached = self.cache[accountId] {
            return cached
        }
        let value = self.defaults.data(forKey: self.key(accountId)).flatMap { try? JSONDecoder().decode(AyuGramBioNowPlayingConfig.self, from: $0) } ?? AyuGramBioNowPlayingConfig()
        self.cache[accountId] = value
        return value
    }

    public func update(accountId: Int64, _ transform: (inout AyuGramBioNowPlayingConfig) -> Void) {
        self.lock.lock()
        let previous = self.read(accountId: accountId)
        var value = previous
        transform(&value)
        let changed = value != previous
        if changed {
            self.cache[accountId] = value
            if let data = try? JSONEncoder().encode(value) {
                self.defaults.set(data, forKey: self.key(accountId))
            }
        }
        self.lock.unlock()
        if changed {
            NotificationCenter.default.post(name: Self.didChange, object: self, userInfo: ["accountId": accountId])
        }
    }

    public func currentTrack(accountId: Int64) -> AyuGramBioNowPlayingTrack? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.tracks[accountId]
    }

    public func setCurrentTrack(accountId: Int64, track: AyuGramBioNowPlayingTrack?) {
        self.lock.lock()
        let changed = self.tracks[accountId] != track
        self.tracks[accountId] = track
        self.lock.unlock()
        if changed {
            NotificationCenter.default.post(name: Self.trackDidChange, object: self, userInfo: ["accountId": accountId])
        }
    }
}
