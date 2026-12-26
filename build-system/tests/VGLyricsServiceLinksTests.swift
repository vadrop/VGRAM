import Foundation

@main
struct VGLyricsServiceLinksTests {
    static func main() {
        let title = "Тест +&/?#%"
        let artist = "Артист Юникод +&/?#%"
        let query = title + " " + artist
        precondition(VGLyricsService.allCases == [.appleMusic, .yandexMusic, .spotify, .soundCloud])
        precondition(VGLyricsService.allCases.map(\.name) == ["Apple Music", "Яндекс Музыка", "Spotify", "SoundCloud"])
        for service in VGLyricsService.allCases {
            let url = service.url(title: " " + title + " ", artist: artist, storefront: "RU")!
            let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
            precondition(parts.scheme == "https" && parts.user == nil && parts.password == nil && parts.port == nil && parts.fragment == nil)
            let raw = url.absoluteString.uppercased()
            for encoded in ["%2B", "%26", "%2F", "%3F", "%23", "%25"] {
                precondition(raw.contains(encoded), "\(service.name): missing \(encoded)")
            }
            switch service {
            case .appleMusic:
                precondition(parts.host == "music.apple.com" && parts.path == "/ru/search")
                precondition(parts.queryItems == [URLQueryItem(name: "term", value: query)])
            case .yandexMusic:
                precondition(parts.host == "music.yandex.ru" && parts.path == "/search")
                precondition(parts.queryItems == [URLQueryItem(name: "text", value: query)])
            case .spotify:
                precondition(parts.host == "open.spotify.com" && parts.query == nil)
                precondition(parts.percentEncodedPath.split(separator: "/").count == 2)
                precondition(parts.percentEncodedPath.hasPrefix("/search/"))
                precondition(String(parts.percentEncodedPath.dropFirst("/search/".count)).removingPercentEncoding == query)
            case .soundCloud:
                precondition(parts.host == "soundcloud.com" && parts.path == "/search/sounds")
                precondition(parts.queryItems == [URLQueryItem(name: "q", value: query)])
            }
        }
        let apple = VGLyricsService.appleMusic
        let validAlbumTrack = "https://music.apple.com/ru/album/example/123456789?i=987654321"
        let validSong = "https://music.apple.com/us/song/example/123456789"
        for valid in [validAlbumTrack, validSong] {
            precondition(apple.url(title: title, artist: artist, appleTrackURL: valid)?.absoluteString == valid)
        }
        for invalid in [
            "http://music.apple.com/us/song/example/123",
            "https://music.apple.com.evil.example/us/song/example/123",
            "https://music.apple.com@evil.example/us/song/example/123",
            "https://evil@music.apple.com/us/song/example/123",
            "https://music.apple.com:443/us/song/example/123",
            "https://music.apple.com/us/artist/example/123",
            "https://music.apple.com/us/album/example/123",
            "https://music.apple.com/us/album/example/123?i=foo",
            "https://music.apple.com/us/album/example/123?i=0",
            "https://music.apple.com/us/album/example/123?i=42&i=43",
            "https://music.apple.com/us/song/example/123#unexpected",
            "https://music.apple.com/us/song/example/0",
            "https://%6dusic.apple.com/us/song/example/123"
        ] {
            let fallback = apple.url(title: title, artist: artist, storefront: "../bad?country=x", appleTrackURL: invalid)!
            let parts = URLComponents(url: fallback, resolvingAgainstBaseURL: false)!
            precondition(parts.host == "music.apple.com" && parts.path == "/us/search", invalid)
            precondition(parts.queryItems == [URLQueryItem(name: "term", value: query)])
        }
        precondition(apple.url(title: " ", artist: "\n") == nil)
        precondition(apple.url(title: "Only title", artist: "")?.absoluteString.contains("Only%20title") == true)
        print("Official services order, Unicode/reserved character encoding, Spotify path segment and strict Apple track links passed")
    }
}
