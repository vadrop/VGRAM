import Foundation

/// Opens music service pages only. No search request, lyrics retrieval or
/// playback-provider change is performed here.
enum VGLyricsService: CaseIterable, Equatable {
    case appleMusic
    case yandexMusic
    case spotify
    case soundCloud

    var name: String {
        switch self {
        case .appleMusic: return "Apple Music"
        case .yandexMusic: return "Яндекс Музыка"
        case .spotify: return "Spotify"
        case .soundCloud: return "SoundCloud"
        }
    }

    private static let unreserved = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")

    private static func country(_ value: String) -> String {
        let country = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard country.utf8.count == 2, country.utf8.allSatisfy({ (97...122).contains($0) }) else {
            return "us"
        }
        return country
    }

    private static func isNumericId<S: StringProtocol>(_ value: S) -> Bool {
        let bytes = value.utf8
        return !bytes.isEmpty && bytes.allSatisfy { (48...57).contains($0) } && bytes.contains { $0 != 48 }
    }

    /// Use an actual Apple Music track URL only when the already available
    /// metadata points directly to that official HTTPS host. Album links need
    /// a track identifier; non-track, redirect and arbitrary URLs fall back
    /// to the ordinary service search.
    private static func appleTrackLink(_ raw: String?) -> URL? {
        guard let raw,
              !raw.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }),
              !raw.contains("\\") else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        // Inspect the literal authority too; do not rely on Foundation's
        // normalization of encoded hosts, empty ports or an escaped userinfo.
        guard let separator = trimmed.range(of: "://"),
              trimmed[..<separator.lowerBound].lowercased() == "https",
              trimmed[separator.upperBound...].prefix(while: { $0 != "/" && $0 != "?" && $0 != "#" }).lowercased() == "music.apple.com",
              let parts = URLComponents(string: trimmed),
              parts.scheme?.lowercased() == "https",
              parts.host?.lowercased() == "music.apple.com",
              parts.percentEncodedHost?.lowercased() == "music.apple.com",
              parts.user == nil, parts.password == nil, parts.port == nil, parts.fragment == nil else {
            return nil
        }
        let path = parts.path.split(separator: "/")
        guard path.count >= 3,
              !path.contains(".") && !path.contains(".."),
              path[0].utf8.count == 2,
              path[0].lowercased().utf8.allSatisfy({ (97...122).contains($0) }),
              let itemId = path.last, isNumericId(itemId) else {
            return nil
        }
        if path[1] == "song" {
            return parts.url
        }
        if path[1] == "album" {
            let trackIds = (parts.queryItems ?? []).filter { $0.name == "i" }
            if trackIds.count == 1, let trackId = trackIds[0].value, isNumericId(trackId) {
                return parts.url
            }
        }
        return nil
    }

    /// The query is escaped as a complete component, not interpolated into
    /// a URL. Literal +, &, /, ?, # and % stay part of the song metadata,
    /// including Spotify's single search path segment.
    func url(title: String, artist: String, storefront: String = "us", appleTrackURL: String? = nil) -> URL? {
        if self == .appleMusic, let track = Self.appleTrackLink(appleTrackURL) {
            return track
        }
        let query = String([title, artist].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ").prefix(240))
        guard !query.isEmpty,
              let encoded = query.addingPercentEncoding(withAllowedCharacters: Self.unreserved) else {
            return nil
        }
        var parts = URLComponents()
        parts.scheme = "https"
        switch self {
        case .appleMusic:
            parts.host = "music.apple.com"
            parts.path = "/\(Self.country(storefront))/search"
            parts.percentEncodedQuery = "term=" + encoded
        case .yandexMusic:
            parts.host = "music.yandex.ru"
            parts.path = "/search"
            parts.percentEncodedQuery = "text=" + encoded
        case .spotify:
            parts.host = "open.spotify.com"
            parts.percentEncodedPath = "/search/" + encoded
        case .soundCloud:
            parts.host = "soundcloud.com"
            parts.path = "/search/sounds"
            parts.percentEncodedQuery = "q=" + encoded
        }
        return parts.url
    }
}
