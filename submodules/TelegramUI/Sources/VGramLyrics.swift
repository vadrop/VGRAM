// MARK: VGRAM — song lyrics in time with the music, like Apple Music. The words come from LRCLIB (a free public
// lyrics library; only the song title, artist and length are sent). The current line is lit and the list scrolls
// by itself; a tap on a line jumps the song there.
import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import AccountContext
import UniversalMediaPlayer

private struct VGLyricsLine {
    let time: Double?
    let text: String
}

private func vgParseLyrics(synced: String?, plain: String?) -> [VGLyricsLine] {
    if let synced, !synced.isEmpty {
        var lines: [VGLyricsLine] = []
        for raw in synced.components(separatedBy: .newlines) {
            var rest = Substring(raw)
            var times: [Double] = []
            while rest.hasPrefix("["), let close = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex) ..< close]
                let parts = tag.split(separator: ":")
                if parts.count == 2, let minutes = Double(parts[0]), let seconds = Double(parts[1]) {
                    times.append(minutes * 60.0 + seconds)
                }
                rest = rest[rest.index(after: close)...]
            }
            let text = rest.trimmingCharacters(in: .whitespaces)
            for time in times {
                lines.append(VGLyricsLine(time: time, text: text.isEmpty ? "♪" : text))
            }
        }
        lines.sort(by: { ($0.time ?? 0.0) < ($1.time ?? 0.0) })
        if !lines.isEmpty {
            return lines
        }
    }
    if let plain, !plain.isEmpty {
        return plain.components(separatedBy: .newlines).map { VGLyricsLine(time: nil, text: $0) }
    }
    return []
}

private func vgFetchLyrics(title: String, artist: String, duration: Double, completion: @escaping ([VGLyricsLine]) -> Void) {
    func request(_ path: String, _ items: [URLQueryItem], _ handler: @escaping (Any?) -> Void) {
        var components = URLComponents(string: "https://lrclib.net" + path)
        components?.queryItems = items
        guard let url = components?.url else {
            handler(nil)
            return
        }
        var urlRequest = URLRequest(url: url)
        urlRequest.timeoutInterval = 12.0
        urlRequest.setValue("VGRAM (https://github.com/vadrop/VGRAM)", forHTTPHeaderField: "User-Agent")
        URLSession.shared.dataTask(with: urlRequest, completionHandler: { data, _, _ in
            handler(data.flatMap { try? JSONSerialization.jsonObject(with: $0) })
        }).resume()
    }
    var items = [URLQueryItem(name: "track_name", value: title)]
    if !artist.isEmpty {
        items.append(URLQueryItem(name: "artist_name", value: artist))
    }
    var exactItems = items
    if duration > 1.0 {
        exactItems.append(URLQueryItem(name: "duration", value: "\(Int(duration.rounded()))"))
    }
    request("/api/get", exactItems, { result in
        if let object = result as? [String: Any] {
            let lines = vgParseLyrics(synced: object["syncedLyrics"] as? String, plain: object["plainLyrics"] as? String)
            if !lines.isEmpty {
                DispatchQueue.main.async { completion(lines) }
                return
            }
        }
        request("/api/search", items, { result in
            var best: [VGLyricsLine] = []
            if let list = result as? [[String: Any]] {
                for object in list {
                    let lines = vgParseLyrics(synced: object["syncedLyrics"] as? String, plain: object["plainLyrics"] as? String)
                    if lines.first?.time != nil {
                        best = lines
                        break
                    }
                    if best.isEmpty {
                        best = lines
                    }
                }
            }
            DispatchQueue.main.async { completion(best) }
        })
    })
}

final class VGLyricsViewController: UIViewController {
    private let context: AccountContext
    private let scrollView = UIScrollView()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let statusLabel = UILabel()
    private var labels: [UILabel] = []
    private var lines: [VGLyricsLine] = []
    private var currentIndex: Int = -1
    private var stateDisposable: Disposable?
    private var timer: Foundation.Timer?
    private var status: MediaPlayerStatus?
    private var loadedKey: String?
    private let ru: Bool

    init(context: AccountContext) {
        self.context = context
        self.ru = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.hasPrefix("ru")
        super.init(nibName: nil, bundle: nil)
        self.modalPresentationStyle = .pageSheet
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        self.stateDisposable?.dispose()
        self.timer?.invalidate()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .black
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
        blur.frame = self.view.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.view.addSubview(blur)

        self.titleLabel.font = .systemFont(ofSize: 20.0, weight: .bold)
        self.titleLabel.textColor = .white
        self.titleLabel.textAlignment = .center
        self.artistLabel.font = .systemFont(ofSize: 15.0, weight: .regular)
        self.artistLabel.textColor = UIColor(white: 1.0, alpha: 0.6)
        self.artistLabel.textAlignment = .center
        self.statusLabel.font = .systemFont(ofSize: 17.0, weight: .medium)
        self.statusLabel.textColor = UIColor(white: 1.0, alpha: 0.6)
        self.statusLabel.textAlignment = .center
        self.statusLabel.numberOfLines = 0
        self.statusLabel.text = self.ru ? "Ищу текст песни…" : "Looking for the lyrics…"
        self.scrollView.showsVerticalScrollIndicator = false
        self.scrollView.alwaysBounceVertical = true
        self.view.addSubview(self.titleLabel)
        self.view.addSubview(self.artistLabel)
        self.view.addSubview(self.scrollView)
        self.view.addSubview(self.statusLabel)

        self.stateDisposable = (self.context.sharedContext.mediaManager.globalMediaPlayerState
        |> deliverOnMainQueue).start(next: { [weak self] value in
            guard let self, let value, case let .state(state) = value.1 else {
                return
            }
            self.status = state.status
            var title = ""
            var artist = ""
            if case let .music(titleValue, performer, _, _, _) = state.item.displayData {
                title = titleValue ?? ""
                artist = performer ?? ""
            }
            self.titleLabel.text = title.isEmpty ? (self.ru ? "Без названия" : "Untitled") : title
            self.artistLabel.text = artist
            let key = "\(title)|\(artist)"
            if key != self.loadedKey, !title.isEmpty {
                self.loadedKey = key
                self.load(title: title, artist: artist, duration: state.status.duration)
            }
        })
        self.timer = Foundation.Timer.scheduledTimer(withTimeInterval: 0.15, repeats: true, block: { [weak self] _ in
            self?.tick()
        })
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = self.view.bounds.width
        let top = self.view.safeAreaInsets.top + 24.0
        self.titleLabel.frame = CGRect(x: 20.0, y: top, width: width - 40.0, height: 26.0)
        self.artistLabel.frame = CGRect(x: 20.0, y: top + 28.0, width: width - 40.0, height: 20.0)
        let listTop = top + 60.0
        self.scrollView.frame = CGRect(x: 0.0, y: listTop, width: width, height: self.view.bounds.height - listTop)
        self.statusLabel.frame = CGRect(x: 30.0, y: listTop + 40.0, width: width - 60.0, height: 80.0)
        self.layoutLines()
    }

    private func load(title: String, artist: String, duration: Double) {
        self.lines = []
        self.rebuildLabels()
        self.statusLabel.isHidden = false
        self.statusLabel.text = self.ru ? "Ищу текст песни…" : "Looking for the lyrics…"
        vgFetchLyrics(title: title, artist: artist, duration: duration, completion: { [weak self] lines in
            guard let self, self.loadedKey == "\(title)|\(artist)" else {
                return
            }
            self.lines = lines
            self.statusLabel.isHidden = !lines.isEmpty
            self.statusLabel.text = self.ru ? "Текст этой песни не нашёлся" : "No lyrics found for this song"
            self.rebuildLabels()
        })
    }

    private func rebuildLabels() {
        for label in self.labels {
            label.removeFromSuperview()
        }
        self.labels = []
        self.currentIndex = -1
        let synced = self.lines.first?.time != nil
        for (index, line) in self.lines.enumerated() {
            let label = UILabel()
            label.numberOfLines = 0
            label.text = line.text
            label.font = .systemFont(ofSize: synced ? 26.0 : 20.0, weight: .bold)
            label.textColor = UIColor(white: 1.0, alpha: synced ? 0.35 : 0.9)
            label.tag = index
            label.isUserInteractionEnabled = synced
            label.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.lineTapped(_:))))
            self.scrollView.addSubview(label)
            self.labels.append(label)
        }
        self.layoutLines()
    }

    private func layoutLines() {
        let width = self.scrollView.bounds.width - 48.0
        var y: CGFloat = 20.0
        for label in self.labels {
            let size = label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
            label.frame = CGRect(x: 24.0, y: y, width: width, height: ceil(size.height))
            y += ceil(size.height) + 18.0
        }
        self.scrollView.contentSize = CGSize(width: self.scrollView.bounds.width, height: y + self.scrollView.bounds.height * 0.5)
    }

    private func currentTime() -> Double? {
        guard let status = self.status else {
            return nil
        }
        if case .playing = status.status {
            return status.timestamp + (CACurrentMediaTime() - status.generationTimestamp) * status.baseRate
        }
        return status.timestamp
    }

    private func tick() {
        guard let time = self.currentTime(), self.lines.first?.time != nil else {
            return
        }
        var index = -1
        for (i, line) in self.lines.enumerated() {
            if let lineTime = line.time, lineTime <= time + 0.15 {
                index = i
            } else {
                break
            }
        }
        if index == self.currentIndex {
            return
        }
        self.currentIndex = index
        UIView.animate(withDuration: 0.3, animations: {
            for (i, label) in self.labels.enumerated() {
                label.textColor = UIColor(white: 1.0, alpha: i == index ? 1.0 : 0.35)
                label.transform = i == index ? CGAffineTransform(scaleX: 1.04, y: 1.04) : .identity
            }
        })
        if index >= 0, index < self.labels.count, !self.scrollView.isTracking, !self.scrollView.isDecelerating {
            let label = self.labels[index]
            let offset = max(0.0, label.frame.midY - self.scrollView.bounds.height * 0.32)
            self.scrollView.setContentOffset(CGPoint(x: 0.0, y: offset), animated: true)
        }
    }

    @objc private func lineTapped(_ recognizer: UITapGestureRecognizer) {
        guard let index = recognizer.view?.tag, index < self.lines.count, let time = self.lines[index].time else {
            return
        }
        self.context.sharedContext.mediaManager.playlistControl(.seek(time), type: .music)
    }
}

func vgLyricsEnabled() -> Bool {
    return (UserDefaults.standard.object(forKey: "vadogram.lyrics") as? Bool) ?? true
}

func vgPresentLyrics(context: AccountContext) {
    vgTopViewController()?.present(VGLyricsViewController(context: context), animated: true)
}
