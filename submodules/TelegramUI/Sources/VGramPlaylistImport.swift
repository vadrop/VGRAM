import Foundation
import UIKit
import PhotosUI
import Vision
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import UndoUI

// MARK: VGRAM — moving a playlist from VK Music, Yandex Music or Apple Music (item 229). Songs from those services
// can't be copied, so only the list of songs comes over: from a public link, from text, or read off screenshots.
// Every song is then found by the music search bot, saved to Saved Messages and put into a new VGRAM playlist.

struct VGImportTrack: Equatable {
    var title: String
    var artist: String

    var query: String {
        return artist.isEmpty ? title : artist + " " + title
    }

    var display: String {
        return artist.isEmpty ? title : artist + " — " + title
    }
}

private func vgImportKey(_ text: String) -> String {
    let folded = text.lowercased().folding(options: [.diacriticInsensitive], locale: nil).replacingOccurrences(of: "ё", with: "е")
    return String(folded.map { $0.isLetter || $0.isNumber ? $0 : " " }).split(separator: " ").joined(separator: " ")
}

// MARK: Text
/// One song a line: "Artist — Title", "Artist - Title" or just the title; numbers and times around it are dropped.
func vgParseTrackList(_ text: String) -> [VGImportTrack] {
    var result: [VGImportTrack] = []
    for raw in text.replacingOccurrences(of: "\r", with: "").components(separatedBy: "\n") {
        var line = raw.trimmingCharacters(in: .whitespaces)
        if line.isEmpty || line.lowercased().hasPrefix("http") {
            continue
        }
        // "12. ", "12) ", "012 "
        if let range = line.range(of: "^\\s*\\d{1,4}\\s*[\\.\\)]?\\s+", options: .regularExpression) {
            line.removeSubrange(range)
        }
        // A time at the end: "3:45"
        if let range = line.range(of: "\\s*\\(?\\d{1,2}:\\d{2}(:\\d{2})?\\)?\\s*$", options: .regularExpression) {
            line.removeSubrange(range)
        }
        line = line.trimmingCharacters(in: .whitespaces)
        if line.count < 2 {
            continue
        }
        var track = VGImportTrack(title: line, artist: "")
        for separator in [" — ", " – ", " - ", "—", " -- "] {
            if let range = line.range(of: separator) {
                let left = String(line[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                let right = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                if !left.isEmpty && !right.isEmpty {
                    track = VGImportTrack(title: right, artist: left)
                }
                break
            }
        }
        if !result.contains(track) {
            result.append(track)
        }
    }
    return result
}

// MARK: Links
private let vgImportUserAgent = "Mozilla/5.0 (iPhone; CPU iPhone OS 17_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.5 Mobile/15E148 Safari/604.1"

private func vgImportGet(_ url: URL, completion: @escaping (Data?) -> Void) {
    var request = URLRequest(url: url, timeoutInterval: 20.0)
    request.setValue(vgImportUserAgent, forHTTPHeaderField: "User-Agent")
    request.setValue("ru,en;q=0.8", forHTTPHeaderField: "Accept-Language")
    URLSession.shared.dataTask(with: request, completionHandler: { data, response, _ in
        let ok = ((response as? HTTPURLResponse)?.statusCode ?? 0) < 400
        DispatchQueue.main.async {
            completion(ok ? data : nil)
        }
    }).resume()
}

private func vgFirstMatch(_ pattern: String, in text: String) -> [String]? {
    guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]), let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else {
        return nil
    }
    var groups: [String] = []
    for index in 1 ..< match.numberOfRanges {
        if let range = Range(match.range(at: index), in: text) {
            groups.append(String(text[range]))
        } else {
            groups.append("")
        }
    }
    return groups
}

/// Yandex Music's public answer for a playlist or an album.
private func vgYandexTracks(_ json: Any) -> (String?, [VGImportTrack]) {
    guard let root = json as? [String: Any], let result = root["result"] as? [String: Any] else {
        return (nil, [])
    }
    let name = result["title"] as? String
    var items: [[String: Any]] = []
    if let tracks = result["tracks"] as? [[String: Any]] {
        items = tracks.map { ($0["track"] as? [String: Any]) ?? $0 }
    } else if let volumes = result["volumes"] as? [[[String: Any]]] {
        items = volumes.flatMap { $0 }
    }
    let tracks: [VGImportTrack] = items.compactMap { item in
        guard let title = item["title"] as? String, !title.isEmpty else {
            return nil
        }
        let artists = (item["artists"] as? [[String: Any]] ?? []).compactMap { $0["name"] as? String }
        return VGImportTrack(title: title, artist: artists.joined(separator: ", "))
    }
    return (name, tracks)
}

/// Songs described inside a page: schema.org lists, and any object with a title and an artist name (Apple Music).
private func vgTracksInPage(_ html: String) -> (String?, [VGImportTrack]) {
    var name = vgFirstMatch("<meta[^>]+property=\"og:title\"[^>]+content=\"([^\"]+)\"", in: html)?.first
    var tracks: [VGImportTrack] = []
    func add(_ title: String?, _ artist: String?) {
        guard let title = title?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else {
            return
        }
        let track = VGImportTrack(title: title, artist: (artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines))
        if !tracks.contains(track) {
            tracks.append(track)
        }
    }
    func artistName(_ value: Any?) -> String? {
        if let object = value as? [String: Any] {
            return object["name"] as? String
        }
        if let list = value as? [[String: Any]] {
            return list.compactMap { $0["name"] as? String }.joined(separator: ", ")
        }
        return value as? String
    }
    func walk(_ value: Any, depth: Int) {
        if depth > 40 {
            return
        }
        if let object = value as? [String: Any] {
            let type = object["@type"] as? String
            if type == "MusicRecording" {
                add(object["name"] as? String, artistName(object["byArtist"]))
            } else if let title = object["title"] as? String, let artist = object["artistName"] as? String {
                // Apple Music
                add(title, artist)
            } else if let uri = object["uri"] as? String, uri.hasPrefix("spotify:track:"), let title = (object["title"] as? String) ?? (object["name"] as? String) {
                // Spotify's embedded player
                add(title, (object["subtitle"] as? String) ?? artistName(object["artists"]))
            } else if (object["kind"] as? String) == "track", let title = object["title"] as? String {
                // SoundCloud
                let publisher = object["publisher_metadata"] as? [String: Any]
                let user = object["user"] as? [String: Any]
                add(title, (publisher?["artist"] as? String) ?? (user?["username"] as? String))
            } else if let title = object["title"] as? String, let artists = object["artists"] as? [[String: Any]], !artists.isEmpty {
                // Zvuk, Deezer-like and other pages: a title with a list of artists
                add(title, artists.compactMap { ($0["name"] as? String) ?? ($0["title"] as? String) }.joined(separator: ", "))
            } else if (type == "MusicPlaylist" || type == "MusicAlbum"), name == nil {
                name = object["name"] as? String
            }
            for (_, child) in object {
                walk(child, depth: depth + 1)
            }
        } else if let list = value as? [Any] {
            for child in list {
                walk(child, depth: depth + 1)
            }
        }
    }
    if let regex = try? NSRegularExpression(pattern: "<script[^>]*type=\"application/(ld\\+)?json\"[^>]*>([\\s\\S]*?)</script>", options: [.caseInsensitive]) {
        for match in regex.matches(in: html, range: NSRange(html.startIndex..., in: html)) {
            guard let range = Range(match.range(at: 2), in: html), let data = String(html[range]).data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) else {
                continue
            }
            walk(json, depth: 0)
        }
    }
    // SoundCloud keeps its data in a script that assigns it
    if let range = html.range(of: "window.__sc_hydration = "), let end = html.range(of: ";</script>", range: range.upperBound ..< html.endIndex), let data = String(html[range.upperBound ..< end.lowerBound]).data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) {
        walk(json, depth: 0)
    }
    if let value = name {
        name = value.replacingOccurrences(of: "&amp;", with: "&").replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&#39;", with: "'")
    }
    return (name, tracks)
}

/// Reads a public playlist link. `completion` gets the playlist's name and its songs (empty when it can't be read).
func vgReadPlaylistLink(_ link: String, completion: @escaping (String?, [VGImportTrack]) -> Void) {
    guard let url = URL(string: link.trimmingCharacters(in: .whitespacesAndNewlines)), url.scheme == "https" || url.scheme == "http", let host = url.host?.lowercased() else {
        completion(nil, [])
        return
    }
    // Short share links (spotify.link, deezer.page.link, on.soundcloud.com…) first lead to the real address
    if host.hasSuffix("spotify.link") || host.hasSuffix("page.link") || host == "on.soundcloud.com" || host == "link.deezer.com" || host == "zvuk.link" {
        var request = URLRequest(url: url, timeoutInterval: 20.0)
        request.setValue(vgImportUserAgent, forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: request, completionHandler: { _, response, _ in
            DispatchQueue.main.async {
                if let final = response?.url, final.host?.lowercased() != host {
                    vgReadPlaylistLink(final.absoluteString, completion: completion)
                } else {
                    completion(nil, [])
                }
            }
        }).resume()
        return
    }
    let readPage: () -> Void = {
        vgImportGet(url, completion: { data in
            guard let data, let html = String(data: data, encoding: .utf8) else {
                completion(nil, [])
                return
            }
            let (name, tracks) = vgTracksInPage(html)
            completion(name, tracks)
        })
    }
    // Spotify: the public embedded player lists the playlist's songs without signing in
    if host.contains("spotify.com"), let groups = vgFirstMatch("/(playlist|album)/([A-Za-z0-9]+)", in: url.path), let embed = URL(string: "https://open.spotify.com/embed/\(groups[0])/\(groups[1])") {
        vgImportGet(embed, completion: { data in
            if let data, let html = String(data: data, encoding: .utf8) {
                let (name, tracks) = vgTracksInPage(html)
                if !tracks.isEmpty {
                    completion(name, tracks)
                    return
                }
            }
            readPage()
        })
        return
    }
    // Deezer: its open API, no key needed
    if host.contains("deezer.com"), let groups = vgFirstMatch("/(playlist|album)/(\\d+)", in: url.path), let api = URL(string: "https://api.deezer.com/\(groups[0])/\(groups[1])") {
        vgImportGet(api, completion: { data in
            if let data, let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let items = (root["tracks"] as? [String: Any])?["data"] as? [[String: Any]] {
                let tracks: [VGImportTrack] = items.compactMap { item in
                    guard let title = item["title"] as? String else {
                        return nil
                    }
                    return VGImportTrack(title: title, artist: ((item["artist"] as? [String: Any])?["name"] as? String) ?? "")
                }
                if !tracks.isEmpty {
                    completion(root["title"] as? String, tracks)
                    return
                }
            }
            readPage()
        })
        return
    }
    if host.contains("music.yandex.") {
        var api: URL?
        let path = url.path
        if let groups = vgFirstMatch("/users/([^/]+)/playlists/(\\d+)", in: path) {
            api = URL(string: "https://api.music.yandex.net/users/\(groups[0].addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? groups[0])/playlists/\(groups[1])")
        } else if let groups = vgFirstMatch("/album/(\\d+)", in: path) {
            api = URL(string: "https://api.music.yandex.net/albums/\(groups[0])/with-tracks")
        } else if let groups = vgFirstMatch("/playlists/([A-Za-z0-9\\-\\.]+)", in: path) {
            api = URL(string: "https://api.music.yandex.net/playlist/\(groups[0])")
        }
        if let api {
            vgImportGet(api, completion: { data in
                if let data, let json = try? JSONSerialization.jsonObject(with: data) {
                    let (name, tracks) = vgYandexTracks(json)
                    if !tracks.isEmpty {
                        completion(name, tracks)
                        return
                    }
                }
                readPage()
            })
            return
        }
    }
    readPage()
}

// MARK: Screenshots
/// Reads the song list off screenshots of the app: the title and the artist are usually two lines, one under the other.
func vgReadTracksFromImages(_ images: [UIImage], completion: @escaping ([VGImportTrack]) -> Void) {
    DispatchQueue.global(qos: .userInitiated).async {
        var lines: [String] = []
        for image in images {
            guard let cgImage = image.cgImage else {
                continue
            }
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            if #available(iOS 16.0, *) {
                request.recognitionLanguages = ["ru-RU", "en-US"]
            }
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            try? handler.perform([request])
            let observations = (request.results ?? []).sorted { $0.boundingBox.midY > $1.boundingBox.midY }
            for observation in observations {
                guard let text = observation.topCandidates(1).first?.string.trimmingCharacters(in: .whitespaces) else {
                    continue
                }
                // The screen's own bits: the clock, times, counters, buttons
                if text.count < 2 || text.range(of: "^[\\d:\\.\\s%]+$", options: .regularExpression) != nil {
                    continue
                }
                let lower = text.lowercased()
                if ["слушать", "перемешать", "плейлист", "моя музыка", "music", "play", "shuffle", "playlist", "треки", "треков", "tracks", "songs", "песни", "добавить", "edit", "изменить"].contains(where: { lower == $0 || lower.hasPrefix($0 + " ") && text.count < 20 }) {
                    continue
                }
                lines.append(text)
            }
        }
        var tracks: [VGImportTrack] = []
        var index = 0
        while index < lines.count {
            let line = lines[index]
            if line.contains(" — ") || line.contains(" - ") || line.contains(" – ") {
                tracks.append(contentsOf: vgParseTrackList(line))
                index += 1
            } else if index + 1 < lines.count {
                tracks.append(VGImportTrack(title: line, artist: lines[index + 1]))
                index += 2
            } else {
                tracks.append(VGImportTrack(title: line, artist: ""))
                index += 1
            }
        }
        var unique: [VGImportTrack] = []
        for track in tracks where !unique.contains(track) {
            unique.append(track)
        }
        DispatchQueue.main.async {
            completion(unique)
        }
    }
}

// MARK: Screen
final class VGPlaylistImportController: UIViewController, PHPickerViewControllerDelegate, UITextViewDelegate {
    private let context: AccountContext
    private let ru: Bool
    private let createPlaylist: (String) -> String
    private let appendSong: (String, EngineMessage.Id) -> Void
    private let finishPlaylist: (String, Int) -> Void
    private var job: VGPlaylistImportJob?
    private let textView = UITextView()
    private let placeholder = UILabel()
    private let hint = UILabel()
    private let screenshotsButton = UIButton(type: .system)
    private let startButton = UIButton(type: .system)
    private let progress = UIProgressView(progressViewStyle: .default)
    private var log: [String] = []
    private var keyboardHeight: CGFloat = 0.0
    private var observers: [NSObjectProtocol] = []

    init(context: AccountContext, createPlaylist: @escaping (String) -> String, appendSong: @escaping (String, EngineMessage.Id) -> Void, finishPlaylist: @escaping (String, Int) -> Void) {
        self.context = context
        self.ru = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.hasPrefix("ru")
        self.createPlaylist = createPlaylist
        self.appendSong = appendSong
        self.finishPlaylist = finishPlaylist
        super.init(nibName: nil, bundle: nil)
        self.title = self.ru ? "Перенос плейлиста" : "Import a Playlist"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        // The import goes on without this screen
        self.job?.detach()
        for observer in self.observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        let ru = self.ru
        self.view.backgroundColor = .systemGroupedBackground
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(self.closePressed))
        // MARK: VGRAM — the keyboard covered the buttons (item 232): «Перенести» is also at the top, a bar over the
        // keyboard hides it or starts the import, and the screen moves up above the keyboard
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: ru ? "Перенести" : "Import", style: .done, target: self, action: #selector(self.startPressed))
        let bar = UIToolbar(frame: CGRect(x: 0.0, y: 0.0, width: 320.0, height: 44.0))
        bar.items = [
            UIBarButtonItem(title: ru ? "Скрыть" : "Hide", style: .plain, target: self, action: #selector(self.hideKeyboard)),
            UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil),
            UIBarButtonItem(title: ru ? "Перенести" : "Import", style: .done, target: self, action: #selector(self.startPressed))
        ]
        bar.sizeToFit()
        self.textView.inputAccessoryView = bar
        self.textView.keyboardDismissMode = .interactive
        let keyboardChanged: (Notification) -> Void = { [weak self] notification in
            guard let self, let frame = (notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue)?.cgRectValue else {
                return
            }
            let local = self.view.convert(frame, from: nil)
            self.keyboardHeight = notification.name == UIResponder.keyboardWillHideNotification ? 0.0 : max(0.0, self.view.bounds.height - local.minY)
            self.view.setNeedsLayout()
            UIView.animate(withDuration: 0.25, animations: {
                self.view.layoutIfNeeded()
            })
        }
        self.observers.append(NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillChangeFrameNotification, object: nil, queue: .main, using: keyboardChanged))
        self.observers.append(NotificationCenter.default.addObserver(forName: UIResponder.keyboardWillHideNotification, object: nil, queue: .main, using: keyboardChanged))

        self.hint.text = ru ? "Вставь ссылку на открытый плейлист: Яндекс Музыка, Apple Music, Spotify, SoundCloud, Deezer, Звук и другие. Или список песен текстом: одна песня в строке, «Исполнитель — Название». Если ссылка не читается (например, ВК Музыка, YouTube Music, Tidal), выбери скриншоты плейлиста." : "Paste a link to a public playlist: Yandex Music, Apple Music, Spotify, SoundCloud, Deezer, Zvuk and others. Or the songs as text: one a line, \"Artist — Title\". If a link can't be read (VK Music, YouTube Music, Tidal), pick screenshots of the playlist."
        self.hint.font = .systemFont(ofSize: 13.0)
        self.hint.textColor = .secondaryLabel
        self.hint.numberOfLines = 0

        self.textView.font = .systemFont(ofSize: 16.0)
        self.textView.backgroundColor = .secondarySystemGroupedBackground
        self.textView.layer.cornerRadius = 12.0
        self.textView.layer.cornerCurve = .continuous
        self.textView.textContainerInset = UIEdgeInsets(top: 12.0, left: 10.0, bottom: 12.0, right: 10.0)
        self.textView.autocorrectionType = .no
        self.textView.delegate = self

        self.placeholder.text = ru ? "Ссылка или список песен" : "A link or a list of songs"
        self.placeholder.font = .systemFont(ofSize: 16.0)
        self.placeholder.textColor = .placeholderText

        var screenshots = UIButton.Configuration.tinted()
        screenshots.title = ru ? "Скриншоты" : "Screenshots"
        screenshots.image = UIImage(systemName: "photo.on.rectangle")
        screenshots.imagePadding = 6.0
        screenshots.cornerStyle = .large
        self.screenshotsButton.configuration = screenshots
        self.screenshotsButton.addTarget(self, action: #selector(self.screenshotsPressed), for: .touchUpInside)

        var start = UIButton.Configuration.filled()
        start.title = ru ? "Перенести" : "Import"
        start.cornerStyle = .large
        self.startButton.configuration = start
        self.startButton.addTarget(self, action: #selector(self.startPressed), for: .touchUpInside)

        self.progress.isHidden = true

        for view in [self.hint, self.textView, self.placeholder, self.screenshotsButton, self.startButton, self.progress] as [UIView] {
            self.view.addSubview(view)
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let insets = self.view.safeAreaInsets
        let width = self.view.bounds.width - 32.0
        var y = insets.top + 12.0
        let hintHeight = self.hint.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        self.hint.frame = CGRect(x: 16.0, y: y, width: width, height: hintHeight)
        y += hintHeight + 12.0
        self.progress.frame = CGRect(x: 16.0, y: y, width: width, height: 4.0)
        if !self.progress.isHidden {
            y += 14.0
        }
        let buttonsHeight: CGFloat = 50.0
        let bottom = self.view.bounds.height - max(self.keyboardHeight, max(insets.bottom, 16.0)) - buttonsHeight - 12.0
        self.textView.frame = CGRect(x: 16.0, y: y, width: width, height: max(120.0, bottom - y))
        self.placeholder.frame = CGRect(x: 31.0, y: y + 12.0, width: width - 30.0, height: 20.0)
        let half = (width - 12.0) / 2.0
        self.screenshotsButton.frame = CGRect(x: 16.0, y: bottom + 12.0, width: half, height: buttonsHeight)
        self.startButton.frame = CGRect(x: 16.0 + half + 12.0, y: bottom + 12.0, width: half, height: buttonsHeight)
    }

    @objc private func hideKeyboard() {
        self.textView.resignFirstResponder()
    }

    func textViewDidChange(_ textView: UITextView) {
        self.placeholder.isHidden = !textView.text.isEmpty
    }

    @objc private func closePressed() {
        // MARK: VGRAM — item 241: closing the screen doesn't stop the import, the songs keep coming into the playlist
        self.job?.detach()
        self.dismiss(animated: true)
    }

    @objc private func stopPressed() {
        self.job?.cancel()
    }

    @objc private func screenshotsPressed() {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 30
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        self.present(picker, animated: true)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard !results.isEmpty else {
            return
        }
        self.setBusy(self.ru ? "Читаю скриншоты…" : "Reading the screenshots…")
        var images: [UIImage?] = Array(repeating: nil, count: results.count)
        let group = DispatchGroup()
        for (index, result) in results.enumerated() {
            group.enter()
            result.itemProvider.loadObject(ofClass: UIImage.self, completionHandler: { object, _ in
                DispatchQueue.main.async {
                    images[index] = object as? UIImage
                    group.leave()
                }
            })
        }
        group.notify(queue: .main, execute: { [weak self] in
            vgReadTracksFromImages(images.compactMap { $0 }, completion: { [weak self] tracks in
                guard let self else {
                    return
                }
                self.setBusy(nil)
                if tracks.isEmpty {
                    self.alert(self.ru ? "На скриншотах не нашлось песен. Попробуй другие или вставь список текстом." : "No songs were found on the screenshots. Try others or paste the list as text.")
                    return
                }
                // Shown as text first, so wrong lines can be fixed before the import
                let current = self.textView.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let list = tracks.map { $0.display }.joined(separator: "\n")
                self.textView.text = current.isEmpty || current.lowercased().hasPrefix("http") ? list : current + "\n" + list
                self.placeholder.isHidden = true
            })
        })
    }

    private func setBusy(_ text: String?) {
        self.startButton.isEnabled = text == nil
        self.screenshotsButton.isEnabled = text == nil
        self.navigationItem.rightBarButtonItem?.isEnabled = text == nil
        self.textView.isEditable = text == nil
        var configuration = self.startButton.configuration
        configuration?.showsActivityIndicator = text != nil
        configuration?.title = text ?? (self.ru ? "Перенести" : "Import")
        self.startButton.configuration = configuration
    }

    private func alert(_ text: String) {
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        self.present(alert, animated: true)
    }

    @objc private func startPressed() {
        let text = self.textView.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            self.alert(self.ru ? "Вставь ссылку или список песен." : "Paste a link or a list of songs.")
            return
        }
        self.textView.resignFirstResponder()
        let lines = text.components(separatedBy: .newlines).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        if lines.count == 1, let link = lines.first, link.lowercased().hasPrefix("http") {
            self.setBusy(self.ru ? "Читаю ссылку…" : "Reading the link…")
            vgReadPlaylistLink(link, completion: { [weak self] name, tracks in
                guard let self else {
                    return
                }
                self.setBusy(nil)
                if tracks.isEmpty {
                    let host = URL(string: link)?.host?.lowercased() ?? ""
                    if host.contains("vk.") {
                        self.alert(self.ru ? "ВК не отдаёт плейлист без входа в аккаунт. Сделай скриншоты плейлиста и выбери их кнопкой «Скриншоты»." : "VK doesn't show a playlist without signing in. Take screenshots of the playlist and pick them with Screenshots.")
                    } else {
                        self.alert(self.ru ? "Не получилось прочитать эту ссылку. Проверь, что плейлист открытый, или вставь список песен текстом либо скриншотами." : "This link couldn't be read. Check that the playlist is public, or paste the songs as text or screenshots.")
                    }
                    return
                }
                self.run(name: name, tracks: tracks)
            })
            return
        }
        let tracks = vgParseTrackList(text)
        guard !tracks.isEmpty else {
            self.alert(self.ru ? "Не нашлось ни одной песни в тексте." : "No songs were found in the text.")
            return
        }
        self.run(name: nil, tracks: tracks)
    }

    private func run(name: String?, tracks: [VGImportTrack]) {
        // MARK: VGRAM — item 241: a new playlist is made at once and fills up in the background,
        // so «Музыка» can be closed and the songs still keep coming in.
        let ru = self.ru
        let formatter = DateFormatter()
        formatter.dateFormat = "d.MM"
        let playlistName = (name?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? ((ru ? "Перенос " : "Imported ") + formatter.string(from: Date()))
        let bot = vgMusicSearchBot() ?? vgDefaultMusicSearchBot
        let key = self.createPlaylist(playlistName)
        let appendSong = self.appendSong
        let finishPlaylist = self.finishPlaylist
        let job = VGPlaylistImportJob(context: self.context, name: playlistName, playlistKey: key, tracks: tracks, bot: bot, ru: ru, appendSong: { id in
            appendSong(key, id)
        }, finished: { found in
            finishPlaylist(key, found)
        })
        self.job = job
        self.log = [ru ? "Плейлист «\(playlistName)» уже создан. Можно закрыть это окно: песни будут добавляться в него дальше сами." : "The playlist \"\(playlistName)\" is made. You can close this screen: the songs keep coming into it on their own."]
        self.textView.text = self.log.joined(separator: "\n")
        self.progress.isHidden = false
        self.progress.progress = 0.0
        self.view.setNeedsLayout()
        self.setBusy(ru ? "Ищу 1 из \(tracks.count)…" : "Finding 1 of \(tracks.count)…")
        self.textView.isEditable = false
        self.title = playlistName
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: ru ? "Остановить" : "Stop", style: .plain, target: self, action: #selector(self.stopPressed))
        job.onUpdate = { [weak self] line in
            guard let self, let job = self.job else {
                return
            }
            let index = min(job.index, job.tracks.count)
            self.progress.setProgress(Float(index) / Float(max(1, job.tracks.count)), animated: true)
            self.setBusy(ru ? "Ищу \(max(1, index)) из \(job.tracks.count)…" : "Finding \(max(1, index)) of \(job.tracks.count)…")
            if let line {
                self.appendLog(line)
            }
        }
        job.onFinish = { [weak self] in
            guard let self, let job = self.job else {
                return
            }
            let text = ru ? "Готово: перенесено \(job.found) из \(job.tracks.count) в плейлист «\(playlistName)»." : "Done: \(job.found) of \(job.tracks.count) moved to the playlist \"\(playlistName)\"."
            self.log = [text + (job.missing.isEmpty ? "" : (ru ? "\nНе нашлось:" : "\nNot found:"))] + job.missing.map { "✗ " + $0.display }
            self.textView.text = self.log.joined(separator: "\n")
            self.setBusy(nil)
            self.startButton.isEnabled = false
            self.navigationItem.rightBarButtonItem = nil
            self.progress.isHidden = true
            self.view.setNeedsLayout()
        }
        job.start()
    }

    private func appendLog(_ line: String) {
        self.log.append(line)
        self.textView.text = self.log.suffix(200).joined(separator: "\n")
        let end = NSRange(location: (self.textView.text as NSString).length, length: 0)
        self.textView.scrollRangeToVisible(end)
    }
}

/// MARK: VGRAM — item 241: one playlist import, kept alive on its own until every song is looked for.
final class VGPlaylistImportJob {
    private static var active: [VGPlaylistImportJob] = []

    /// The import still filling this playlist, if any.
    static func running(playlistKey: String) -> VGPlaylistImportJob? {
        return self.active.first(where: { $0.playlistKey == playlistKey })
    }

    let name: String
    let playlistKey: String
    let tracks: [VGImportTrack]
    private(set) var index = 0
    private(set) var found = 0
    private(set) var missing: [VGImportTrack] = []
    private var isFinished = false
    private var cancelled = false
    private var detached = false
    private let context: AccountContext
    private let bot: String
    private let ru: Bool
    private let appendSong: (EngineMessage.Id) -> Void
    private let finished: (Int) -> Void
    private var disposable: Disposable?
    var onUpdate: ((String?) -> Void)?
    var onFinish: (() -> Void)?

    init(context: AccountContext, name: String, playlistKey: String, tracks: [VGImportTrack], bot: String, ru: Bool, appendSong: @escaping (EngineMessage.Id) -> Void, finished: @escaping (Int) -> Void) {
        self.context = context
        self.name = name
        self.playlistKey = playlistKey
        self.tracks = tracks
        self.bot = bot
        self.ru = ru
        self.appendSong = appendSong
        self.finished = finished
    }

    func start() {
        VGPlaylistImportJob.active.append(self)
        self.step()
    }

    /// The screen is gone: the import carries on and says so with a short note when it ends.
    func detach() {
        self.detached = true
        self.onUpdate = nil
        self.onFinish = nil
    }

    func cancel() {
        guard !self.isFinished else {
            return
        }
        self.cancelled = true
        self.disposable?.dispose()
        self.complete()
    }

    private func complete() {
        guard !self.isFinished else {
            return
        }
        self.isFinished = true
        VGPlaylistImportJob.active.removeAll(where: { $0 === self })
        self.finished(self.found)
        if self.detached {
            let ru = self.ru
            let text = ru ? "Перенос плейлиста «\(self.name)» закончен: \(self.found) из \(self.tracks.count)" : "The playlist \"\(self.name)\" is imported: \(self.found) of \(self.tracks.count)"
            let presentationData = self.context.sharedContext.currentPresentationData.with { $0 }
            self.context.sharedContext.presentGlobalController(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), action: { _ in return false }), nil)
        }
        self.onFinish?()
    }

    private func miss(_ track: VGImportTrack) {
        self.missing.append(track)
        self.onUpdate?("✗ " + track.display)
        Queue.mainQueue().after(0.6, { [weak self] in
            self?.step()
        })
    }

    private func step() {
        guard !self.cancelled, !self.isFinished else {
            return
        }
        guard self.index < self.tracks.count else {
            self.complete()
            return
        }
        let track = self.tracks[self.index]
        self.index += 1
        self.onUpdate?(nil)
        let context = self.context
        let ru = self.ru
        let savedId = context.account.peerId
        var answered = false
        self.disposable?.dispose()
        self.disposable = (vgBotSearch(context: context, bot: self.bot, query: track.query, ru: ru)
        |> take(1)
        |> deliverOnMainQueue).start(next: { [weak self] result in
            answered = true
            guard let self, !self.cancelled else {
                return
            }
            let correlationId = Int64.random(in: 1 ... Int64.max)
            guard case let .results(results, botId) = result, let chosen = vgPickImportResult(results, for: track, ru: ru), let message = context.engine.messages.outgoingMessageWithChatContextResult(to: savedId, threadId: nil, botId: botId, result: chosen, replyToMessageId: nil, replyToStoryId: nil, hideVia: true, silentPosting: true, scheduleTime: nil, sendPaidMessageStars: nil, postpone: false, correlationId: correlationId) else {
                self.miss(track)
                return
            }
            let _ = (enqueueMessages(account: context.account, peerId: savedId, messages: [message])
            |> deliverOnMainQueue).startStandalone(next: { [weak self] ids in
                guard let self, !self.cancelled else {
                    return
                }
                guard let localId = ids.compactMap({ $0 }).first else {
                    self.miss(track)
                    return
                }
                // The song is kept by the id it gets once it's sent: the temporary one disappears after sending
                self.resolveSent(correlationId: correlationId, localId: localId, attempt: 0, completion: { [weak self] id in
                    guard let self, !self.cancelled else {
                        return
                    }
                    self.found += 1
                    self.appendSong(id)
                    self.onUpdate?("✓ " + track.display)
                    // A pause between songs, so the bot and Telegram don't slow us down
                    Queue.mainQueue().after(1.0, { [weak self] in
                        self?.step()
                    })
                })
            })
        }, completed: { [weak self] in
            // The bot's name didn't resolve to anyone: this song is skipped, the rest go on
            Queue.mainQueue().async {
                guard let self, !answered, !self.cancelled else {
                    return
                }
                self.miss(track)
            }
        })
    }

    private func resolveSent(correlationId: Int64, localId: EngineMessage.Id, attempt: Int, completion: @escaping (EngineMessage.Id) -> Void) {
        if let id = self.context.account.pendingMessageManager.synchronouslyLookupCorrelationId(correlationId: correlationId) {
            completion(id)
            return
        }
        if attempt >= 90 {
            completion(localId)
            return
        }
        Queue.mainQueue().after(0.5, { [weak self] in
            self?.resolveSent(correlationId: correlationId, localId: localId, attempt: attempt + 1, completion: completion)
        })
    }
}

/// The bot's answer that is most likely the song asked for.
private func vgPickImportResult(_ results: [ChatContextResult], for track: VGImportTrack, ru: Bool) -> ChatContextResult? {
    let wanted = vgImportKey(track.title)
    let wantedArtist = vgImportKey(track.artist)
    var best: (ChatContextResult, Int)?
    for result in results.prefix(10) {
        let (title, artist) = vgBotResultTitle(result, ru: ru)
        let titleKey = vgImportKey(title)
        let artistKey = vgImportKey(artist)
        var score = 0
        if !wanted.isEmpty && (titleKey == wanted) {
            score += 4
        } else if !wanted.isEmpty && (titleKey.contains(wanted) || wanted.contains(titleKey)) && !titleKey.isEmpty {
            score += 2
        }
        if !wantedArtist.isEmpty && !artistKey.isEmpty && (artistKey.contains(wantedArtist) || wantedArtist.contains(artistKey)) {
            score += 2
        }
        if best == nil || score > best!.1 {
            best = (result, score)
        }
    }
    return best?.0
}
