import SGSimpleSettings
// MARK: VGRAM — item 270 (the Spotify feature of AyuGram build-223501, written anew with Spotify's Web API): shows what
// the Spotify app plays, with cover, progress, controls, a heart for Liked Songs and synced lyrics from VGRAM's own
// lyrics search. The user makes his own app on developer.spotify.com and pastes its Client ID; sign-in is Spotify's own
// page (PKCE, no secret), and the tokens stay in this phone's keychain. Only accounts.spotify.com and api.spotify.com are
// asked. Playback control (play, pause, next, seek) is a Spotify Premium feature of Spotify's API.
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import AuthenticationServices
import CryptoKit
import Security

private let vgSpotifyRedirect = "vgram://spotify-auth"
private let vgSpotifyClientIdKey = "vadogram.spotify.clientId"
private let vgSpotifyKeychainService = "app.vadrop.vgram.spotify"

private func vgSpotifyRu() -> Bool {
    return (Locale.preferredLanguages.first ?? "ru").hasPrefix("ru")
}

// MARK: - Keychain

private enum VGSpotifyKeychain {
    static func set(_ value: String?, account: String) {
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: vgSpotifyKeychainService, kSecAttrAccount as String: account]
        SecItemDelete(base as CFDictionary)
        guard let value, let data = value.data(using: .utf8) else {
            return
        }
        var item = base
        item[kSecValueData as String] = data
        item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(item as CFDictionary, nil)
    }

    static func get(_ account: String) -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: vgSpotifyKeychainService, kSecAttrAccount as String: account, kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}

// MARK: - Sign-in and requests

final class VGSpotify: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = VGSpotify()

    private var session: ASWebAuthenticationSession?
    private weak var anchorWindow: UIWindow?

    var clientId: String {
        get {
            return UserDefaults.standard.string(forKey: vgSpotifyClientIdKey) ?? ""
        }
        set {
            UserDefaults.standard.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: vgSpotifyClientIdKey)
        }
    }

    var isConnected: Bool {
        return VGSpotifyKeychain.get("refresh") != nil
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        return self.anchorWindow ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap { $0.windows }.first(where: { $0.isKeyWindow }) ?? ASPresentationAnchor()
    }

    private static func base64url(_ data: Data) -> String {
        return data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    /// Spotify's own sign-in page; on success the tokens are kept and `completion(nil)` runs, else the reason.
    func connect(from window: UIWindow?, completion: @escaping (String?) -> Void) {
        let clientId = self.clientId
        let ru = vgSpotifyRu()
        guard clientId.count == 32 else {
            completion(ru ? "Вставь Client ID из своего приложения на developer.spotify.com (32 знака)." : "Paste the Client ID of your app on developer.spotify.com (32 characters).")
            return
        }
        var bytes = [UInt8](repeating: 0, count: 48)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = VGSpotify.base64url(Data(bytes))
        let challenge = VGSpotify.base64url(Data(SHA256.hash(data: Data(verifier.utf8))))
        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: clientId),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: vgSpotifyRedirect),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "scope", value: "user-read-playback-state user-modify-playback-state user-read-currently-playing user-library-read user-library-modify user-read-private")
        ]
        guard let url = components.url else {
            completion(nil)
            return
        }
        self.anchorWindow = window
        let session = ASWebAuthenticationSession(url: url, callbackURLScheme: "vgram", completionHandler: { [weak self] callback, error in
            DispatchQueue.main.async {
                self?.session = nil
                guard let callback, let code = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "code" })?.value else {
                    if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                        completion(ru ? "Вход отменён." : "Sign-in cancelled.")
                    } else {
                        completion(ru ? "Spotify не пустил. Проверь Client ID, адрес возврата vgram://spotify-auth в настройках приложения Spotify и что твой аккаунт добавлен в User Management." : "Spotify refused. Check the Client ID, the redirect URI vgram://spotify-auth in your Spotify app and that your account is added under User Management.")
                    }
                    return
                }
                self?.token(form: ["grant_type": "authorization_code", "code": code, "redirect_uri": vgSpotifyRedirect, "client_id": clientId, "code_verifier": verifier], completion: { ok in
                    completion(ok ? nil : (ru ? "Не получилось войти в Spotify. Попробуй ещё раз." : "Could not sign in to Spotify. Try again."))
                })
            }
        })
        session.presentationContextProvider = self
        session.prefersEphemeralWebBrowserSession = false
        self.session = session
        session.start()
    }

    func disconnect() {
        VGSpotifyKeychain.set(nil, account: "access")
        VGSpotifyKeychain.set(nil, account: "refresh")
        VGSpotifyKeychain.set(nil, account: "expires")
    }

    private func token(form: [String: String], completion: @escaping (Bool) -> Void) {
        guard let url = URL(string: "https://accounts.spotify.com/api/token") else {
            completion(false)
            return
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        request.httpBody = form.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")" }.joined(separator: "&").data(using: .utf8)
        URLSession.shared.dataTask(with: request, completionHandler: { data, _, _ in
            var ok = false
            if let data, let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let access = json["access_token"] as? String {
                VGSpotifyKeychain.set(access, account: "access")
                if let refresh = json["refresh_token"] as? String {
                    VGSpotifyKeychain.set(refresh, account: "refresh")
                }
                let expires = Date().timeIntervalSince1970 + ((json["expires_in"] as? Double) ?? 3600.0) - 60.0
                VGSpotifyKeychain.set(String(expires), account: "expires")
                ok = true
            }
            DispatchQueue.main.async {
                completion(ok)
            }
        }).resume()
    }

    private func withAccessToken(_ completion: @escaping (String?) -> Void) {
        let expires = Double(VGSpotifyKeychain.get("expires") ?? "") ?? 0.0
        if let access = VGSpotifyKeychain.get("access"), Date().timeIntervalSince1970 < expires {
            completion(access)
            return
        }
        guard let refresh = VGSpotifyKeychain.get("refresh"), !self.clientId.isEmpty else {
            completion(nil)
            return
        }
        self.token(form: ["grant_type": "refresh_token", "refresh_token": refresh, "client_id": self.clientId], completion: { ok in
            completion(ok ? VGSpotifyKeychain.get("access") : nil)
        })
    }

    /// A Web API request; `completion` gets the HTTP status (0 when nothing came) and the JSON body, on the main queue.
    func request(_ method: String, _ path: String, body: [String: Any]? = nil, completion: @escaping (Int, Any?) -> Void) {
        self.withAccessToken { access in
            guard let access, let url = URL(string: "https://api.spotify.com/v1" + path) else {
                completion(401, nil)
                return
            }
            var request = URLRequest(url: url)
            request.httpMethod = method
            request.setValue("Bearer " + access, forHTTPHeaderField: "Authorization")
            if let body {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
                request.httpBody = try? JSONSerialization.data(withJSONObject: body)
            } else if method != "GET" {
                request.setValue("0", forHTTPHeaderField: "Content-Length")
            }
            URLSession.shared.dataTask(with: request, completionHandler: { data, response, _ in
                let status = (response as? HTTPURLResponse)?.statusCode ?? 0
                let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) }
                DispatchQueue.main.async {
                    completion(status, json)
                }
            }).resume()
        }
    }
}

// MARK: - What is playing

private struct VGSpotifyNowPlaying: Equatable {
    var trackId: String
    var title: String
    var artist: String
    var album: String
    var coverUrl: String?
    var durationMs: Double
    var progressMs: Double
    var isPlaying: Bool
    var shuffle: Bool
    var repeatState: String
    var fetchedAt: Double

    func position(now: Double) -> Double {
        let elapsed = self.isPlaying ? (now - self.fetchedAt) * 1000.0 : 0.0
        return min(self.durationMs, self.progressMs + elapsed) / 1000.0
    }
}

private func vgParseNowPlaying(_ json: Any?) -> VGSpotifyNowPlaying? {
    guard let root = json as? [String: Any], let item = root["item"] as? [String: Any], let id = item["id"] as? String else {
        return nil
    }
    let artists = (item["artists"] as? [[String: Any]])?.compactMap { $0["name"] as? String } ?? []
    let album = item["album"] as? [String: Any]
    let images = (album?["images"] as? [[String: Any]]) ?? []
    return VGSpotifyNowPlaying(
        trackId: id,
        title: (item["name"] as? String) ?? "",
        artist: artists.joined(separator: ", "),
        album: (album?["name"] as? String) ?? "",
        coverUrl: images.first?["url"] as? String,
        durationMs: (item["duration_ms"] as? Double) ?? 0.0,
        progressMs: (root["progress_ms"] as? Double) ?? 0.0,
        isPlaying: (root["is_playing"] as? Bool) ?? false,
        shuffle: (root["shuffle_state"] as? Bool) ?? false,
        repeatState: (root["repeat_state"] as? String) ?? "off",
        fetchedAt: CACurrentMediaTime()
    )
}

// MARK: - The player

final class VGSpotifyPlayerController: UIViewController {
    private let ru = vgSpotifyRu()
    private let backgroundView = UIImageView()
    private let dimView = UIView()
    private let coverView = UIImageView()
    private let sourceLabel = UILabel()
    private let titleLabel = UILabel()
    private let artistLabel = UILabel()
    private let heartButton = UIButton(type: .system)
    private let moreButton = UIButton(type: .system)
    private let progress = UIProgressView(progressViewStyle: .bar)
    private let elapsedLabel = UILabel()
    private let remainingLabel = UILabel()
    private let previousButton = UIButton(type: .system)
    private let playButton = UIButton(type: .system)
    private let nextButton = UIButton(type: .system)
    private let shuffleButton = UIButton(type: .system)
    private let repeatButton = UIButton(type: .system)
    private let lyricsButton = UIButton(type: .system)
    private let lyricsScroll = UIScrollView()
    private let statusLabel = UILabel()
    private var lineLabels: [UILabel] = []
    private var lines: [VGLyricsLine] = []
    private var currentLine = -2
    private var lyricsMode = false
    private var lyricsKey: String?
    private var coverKey: String?
    private var isLiked = false

    private var nowPlaying: VGSpotifyNowPlaying?
    private var pollTimer: Foundation.Timer?
    private var displayLink: CADisplayLink?

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .black
        self.backgroundView.contentMode = .scaleAspectFill
        self.backgroundView.clipsToBounds = true
        self.view.addSubview(self.backgroundView)
        let blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterialDark))
        blur.frame = self.view.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.backgroundView.addSubview(blur)
        self.dimView.backgroundColor = UIColor(white: 0.0, alpha: 0.25)
        self.view.addSubview(self.dimView)

        self.coverView.contentMode = .scaleAspectFill
        self.coverView.clipsToBounds = true
        self.coverView.layer.cornerRadius = 12.0
        self.coverView.backgroundColor = UIColor(white: 1.0, alpha: 0.08)
        self.view.addSubview(self.coverView)

        self.sourceLabel.font = UIFont.systemFont(ofSize: 11.0, weight: .semibold)
        self.sourceLabel.textColor = UIColor(white: 1.0, alpha: 0.6)
        self.sourceLabel.text = self.ru ? "ИГРАЕТ ИЗ SPOTIFY" : "PLAYING FROM SPOTIFY"
        self.view.addSubview(self.sourceLabel)
        self.titleLabel.font = UIFont.systemFont(ofSize: 22.0, weight: .bold)
        self.titleLabel.textColor = .white
        self.view.addSubview(self.titleLabel)
        self.artistLabel.font = UIFont.systemFont(ofSize: 18.0)
        self.artistLabel.textColor = UIColor(white: 1.0, alpha: 0.7)
        self.view.addSubview(self.artistLabel)

        self.progress.trackTintColor = UIColor(white: 1.0, alpha: 0.2)
        self.progress.progressTintColor = UIColor(white: 1.0, alpha: 0.85)
        self.progress.layer.cornerRadius = 2.0
        self.progress.clipsToBounds = true
        self.view.addSubview(self.progress)
        let seek = UITapGestureRecognizer(target: self, action: #selector(self.progressTapped(_:)))
        self.progress.isUserInteractionEnabled = true
        self.progress.addGestureRecognizer(seek)
        for label in [self.elapsedLabel, self.remainingLabel] {
            label.font = UIFont.monospacedDigitSystemFont(ofSize: 12.0, weight: .medium)
            label.textColor = UIColor(white: 1.0, alpha: 0.55)
            self.view.addSubview(label)
        }
        self.remainingLabel.textAlignment = .right

        func setup(_ button: UIButton, _ symbol: String, _ size: CGFloat, _ action: Selector) {
            button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .semibold)), for: .normal)
            button.tintColor = .white
            button.addTarget(self, action: action, for: .touchUpInside)
            self.view.addSubview(button)
        }
        setup(self.previousButton, "backward.fill", 30.0, #selector(self.previousPressed))
        setup(self.playButton, "play.fill", 44.0, #selector(self.playPressed))
        setup(self.nextButton, "forward.fill", 30.0, #selector(self.nextPressed))
        setup(self.heartButton, "heart", 22.0, #selector(self.heartPressed))
        setup(self.shuffleButton, "shuffle", 18.0, #selector(self.shufflePressed))
        setup(self.repeatButton, "repeat", 18.0, #selector(self.repeatPressed))
        setup(self.lyricsButton, "quote.bubble", 20.0, #selector(self.lyricsPressed))
        self.moreButton.setImage(UIImage(systemName: "ellipsis.circle", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22.0, weight: .regular)), for: .normal)
        self.moreButton.tintColor = .white
        self.moreButton.showsMenuAsPrimaryAction = true
        self.view.addSubview(self.moreButton)
        for (button, forward) in [(self.previousButton, false), (self.nextButton, true)] {
            let hold = UILongPressGestureRecognizer(target: self, action: forward ? #selector(self.skimForward(_:)) : #selector(self.skimBack(_:)))
            hold.minimumPressDuration = 0.4
            button.addGestureRecognizer(hold)
        }
        self.updateMenu()

        self.lyricsScroll.showsVerticalScrollIndicator = false
        self.lyricsScroll.isHidden = true
        self.view.addSubview(self.lyricsScroll)
        self.statusLabel.font = UIFont.systemFont(ofSize: 15.0)
        self.statusLabel.textColor = UIColor(white: 1.0, alpha: 0.6)
        self.statusLabel.textAlignment = .center
        self.statusLabel.numberOfLines = 0
        self.view.addSubview(self.statusLabel)

        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(self.closePressed))
        swipe.direction = .down
        self.view.addGestureRecognizer(swipe)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.poll()
        let timer = Foundation.Timer(timeInterval: 2.0, repeats: true, block: { [weak self] _ in
            self?.poll()
        })
        RunLoop.main.add(timer, forMode: .common)
        self.pollTimer = timer
        let link = CADisplayLink(target: VGSpotifyLinkTarget(self), selector: #selector(VGSpotifyLinkTarget.tick))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 10.0, maximum: 30.0, preferred: 30.0)
        link.add(to: .main, forMode: .common)
        self.displayLink = link
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        self.pollTimer?.invalidate()
        self.pollTimer = nil
        self.displayLink?.invalidate()
        self.displayLink = nil
        self.skimTimer?.invalidate()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let bounds = self.view.bounds
        let safe = self.view.safeAreaInsets
        self.backgroundView.frame = bounds
        self.dimView.frame = bounds
        let side: CGFloat = 24.0
        let width = bounds.width - side * 2.0
        let bottom = bounds.height - safe.bottom - 16.0
        self.lyricsButton.frame = CGRect(x: side, y: bottom - 40.0, width: 44.0, height: 40.0)
        self.shuffleButton.frame = CGRect(x: bounds.midX - 22.0 - 60.0, y: bottom - 40.0, width: 44.0, height: 40.0)
        self.repeatButton.frame = CGRect(x: bounds.midX - 22.0 + 60.0, y: bottom - 40.0, width: 44.0, height: 40.0)
        self.moreButton.frame = CGRect(x: bounds.width - side - 44.0, y: bottom - 40.0, width: 44.0, height: 40.0)
        let controlsY = bottom - 40.0 - 24.0 - 64.0
        self.playButton.frame = CGRect(x: bounds.midX - 36.0, y: controlsY, width: 72.0, height: 64.0)
        self.previousButton.frame = CGRect(x: bounds.midX - 36.0 - 96.0, y: controlsY, width: 72.0, height: 64.0)
        self.nextButton.frame = CGRect(x: bounds.midX + 36.0 + 24.0, y: controlsY, width: 72.0, height: 64.0)
        let progressY = controlsY - 40.0
        self.progress.frame = CGRect(x: side, y: progressY, width: width, height: 5.0)
        self.elapsedLabel.frame = CGRect(x: side, y: progressY + 9.0, width: 80.0, height: 16.0)
        self.remainingLabel.frame = CGRect(x: side + width - 80.0, y: progressY + 9.0, width: 80.0, height: 16.0)
        let artistY = progressY - 30.0 - 22.0
        self.artistLabel.frame = CGRect(x: side, y: artistY, width: width - 44.0, height: 22.0)
        self.titleLabel.frame = CGRect(x: side, y: artistY - 30.0, width: width - 44.0, height: 28.0)
        self.heartButton.frame = CGRect(x: side + width - 40.0, y: artistY - 22.0, width: 40.0, height: 40.0)
        self.sourceLabel.frame = CGRect(x: side, y: artistY - 52.0, width: width, height: 16.0)
        let top = safe.top + 24.0
        let coverArea = artistY - 60.0 - top
        if self.lyricsMode {
            let small: CGFloat = 0.0
            self.coverView.frame = CGRect(x: bounds.midX, y: top, width: small, height: small)
            self.coverView.alpha = 0.0
            self.lyricsScroll.frame = CGRect(x: side, y: top, width: width, height: max(0.0, artistY - 64.0 - top))
        } else {
            let coverSide = max(0.0, min(width, coverArea))
            self.coverView.frame = CGRect(x: bounds.midX - coverSide / 2.0, y: top + (coverArea - coverSide) / 2.0, width: coverSide, height: coverSide)
            self.coverView.alpha = 1.0
        }
        self.lyricsScroll.isHidden = !self.lyricsMode
        self.statusLabel.frame = CGRect(x: side, y: top + coverArea / 2.0 - 40.0, width: width, height: 80.0)
        self.layoutLines()
    }

    private func layoutLines() {
        let width = self.lyricsScroll.bounds.width
        var y: CGFloat = self.lyricsScroll.bounds.height * 0.35
        for label in self.lineLabels {
            let size = label.sizeThatFits(CGSize(width: width, height: 1000.0))
            label.frame = CGRect(x: 0.0, y: y, width: width, height: size.height)
            y += size.height + 18.0
        }
        self.lyricsScroll.contentSize = CGSize(width: width, height: y + self.lyricsScroll.bounds.height * 0.5)
    }

    // MARK: Data

    private func poll() {
        VGSpotify.shared.request("GET", "/me/player/currently-playing?additional_types=track", completion: { [weak self] status, json in
            guard let self else {
                return
            }
            if status == 401 {
                self.statusLabel.text = self.ru ? "Spotify не подключён. Подключи его в VGRAM → Spotify." : "Spotify is not connected. Connect it in VGRAM → Spotify."
                return
            }
            guard let now = vgParseNowPlaying(json) else {
                if status == 204 || status == 200 {
                    self.statusLabel.text = self.ru ? "В Spotify сейчас ничего не играет." : "Nothing is playing in Spotify."
                }
                return
            }
            self.statusLabel.text = nil
            let changed = self.nowPlaying?.trackId != now.trackId
            self.nowPlaying = now
            self.titleLabel.text = now.title
            self.artistLabel.text = now.artist
            self.playButton.setImage(UIImage(systemName: now.isPlaying ? "pause.fill" : "play.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 44.0, weight: .semibold)), for: .normal)
            self.shuffleButton.tintColor = now.shuffle ? .white : UIColor(white: 1.0, alpha: 0.45)
            self.repeatButton.setImage(UIImage(systemName: now.repeatState == "track" ? "repeat.1" : "repeat", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18.0, weight: .semibold)), for: .normal)
            self.repeatButton.tintColor = now.repeatState == "off" ? UIColor(white: 1.0, alpha: 0.45) : .white
            if changed {
                self.loadCover(now.coverUrl)
                self.loadLyrics(now)
                self.loadLiked(now.trackId)
                self.updateMenu()
            }
        })
    }

    private func loadCover(_ urlString: String?) {
        guard let urlString, urlString != self.coverKey, let url = URL(string: urlString) else {
            return
        }
        self.coverKey = urlString
        URLSession.shared.dataTask(with: url, completionHandler: { [weak self] data, _, _ in
            guard let data, let image = UIImage(data: data) else {
                return
            }
            DispatchQueue.main.async {
                guard let self, self.coverKey == urlString else {
                    return
                }
                UIView.transition(with: self.coverView, duration: 0.3, options: .transitionCrossDissolve, animations: {
                    self.coverView.image = image
                })
                self.backgroundView.image = image
            }
        }).resume()
    }

    private func loadLiked(_ trackId: String) {
        VGSpotify.shared.request("GET", "/me/tracks/contains?ids=" + trackId, completion: { [weak self] _, json in
            guard let self, self.nowPlaying?.trackId == trackId else {
                return
            }
            self.isLiked = (json as? [Bool])?.first ?? false
            self.heartButton.setImage(UIImage(systemName: self.isLiked ? "heart.fill" : "heart", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22.0, weight: .semibold)), for: .normal)
        })
    }

    private func loadLyrics(_ now: VGSpotifyNowPlaying) {
        let key = now.trackId
        self.lyricsKey = key
        self.lines = []
        self.rebuildLines(searching: true)
        vgFetchLyrics(title: now.title, artist: now.artist, duration: now.durationMs / 1000.0, completion: { [weak self] lines in
            guard let self, self.lyricsKey == key else {
                return
            }
            self.lines = lines
            self.rebuildLines(searching: false)
        })
    }

    private func rebuildLines(searching: Bool) {
        for label in self.lineLabels {
            label.removeFromSuperview()
        }
        self.lineLabels = []
        self.currentLine = -2
        if self.lines.isEmpty {
            let label = UILabel()
            label.numberOfLines = 0
            label.font = UIFont.systemFont(ofSize: 17.0)
            label.textColor = UIColor(white: 1.0, alpha: 0.6)
            label.text = searching ? (self.ru ? "Ищу текст песни…" : "Looking for the lyrics…") : (self.ru ? "Текст этой песни не нашёлся." : "No lyrics found for this song.")
            self.lyricsScroll.addSubview(label)
            self.lineLabels = [label]
        } else {
            for (index, line) in self.lines.enumerated() {
                let label = UILabel()
                label.numberOfLines = 0
                label.font = UIFont.systemFont(ofSize: 26.0, weight: .bold)
                label.textColor = UIColor(white: 1.0, alpha: line.time == nil ? 0.85 : 0.35)
                label.text = line.text.isEmpty ? "♪" : line.text
                label.tag = index
                label.isUserInteractionEnabled = true
                label.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.lineTapped(_:))))
                self.lyricsScroll.addSubview(label)
                self.lineLabels.append(label)
            }
        }
        self.layoutLines()
    }

    fileprivate func tick() {
        guard let now = self.nowPlaying else {
            return
        }
        let position = now.position(now: CACurrentMediaTime())
        let duration = max(1.0, now.durationMs / 1000.0)
        self.progress.progress = Float(position / duration)
        self.elapsedLabel.text = VGSpotifyPlayerController.time(position)
        self.remainingLabel.text = "-" + VGSpotifyPlayerController.time(max(0.0, duration - position))
        guard self.lyricsMode, self.lines.first?.time != nil else {
            return
        }
        var index = -1
        for (i, line) in self.lines.enumerated() {
            if let time = line.time, time <= position {
                index = i
            }
        }
        if index != self.currentLine {
            self.currentLine = index
            for (i, label) in self.lineLabels.enumerated() {
                label.textColor = UIColor(white: 1.0, alpha: i == index ? 1.0 : 0.35)
            }
            if index >= 0, index < self.lineLabels.count {
                let label = self.lineLabels[index]
                let target = max(0.0, min(label.frame.minY - self.lyricsScroll.bounds.height * 0.35, self.lyricsScroll.contentSize.height - self.lyricsScroll.bounds.height))
                self.lyricsScroll.setContentOffset(CGPoint(x: 0.0, y: target), animated: true)
            }
        }
    }

    private static func time(_ seconds: Double) -> String {
        let total = Int(seconds.rounded(.down))
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    // MARK: Actions

    private func control(_ method: String, _ path: String) {
        VGSpotify.shared.request(method, path, completion: { [weak self] status, _ in
            guard let self else {
                return
            }
            if status == 403 {
                self.toast(self.ru ? "Управлять музыкой через Spotify можно только с Spotify Premium." : "Controlling playback needs Spotify Premium.")
            } else if status == 404 {
                self.toast(self.ru ? "Spotify сейчас не играет ни на одном устройстве. Открой Spotify." : "Spotify is not playing on any device. Open Spotify.")
            }
            Queue.mainQueue().after(0.4) { [weak self] in
                self?.poll()
            }
        })
    }

    private func toast(_ text: String) {
        let alert = UIAlertController(title: nil, message: text, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        self.present(alert, animated: true)
    }

    @objc private func playPressed() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let playing = self.nowPlaying?.isPlaying ?? false
        self.control("PUT", playing ? "/me/player/pause" : "/me/player/play")
    }

    @objc private func previousPressed() {
        self.control("POST", "/me/player/previous")
    }

    @objc private func nextPressed() {
        self.control("POST", "/me/player/next")
    }

    @objc private func shufflePressed() {
        self.control("PUT", "/me/player/shuffle?state=" + ((self.nowPlaying?.shuffle ?? false) ? "false" : "true"))
    }

    @objc private func repeatPressed() {
        let next: String
        switch self.nowPlaying?.repeatState ?? "off" {
        case "off":
            next = "context"
        case "context":
            next = "track"
        default:
            next = "off"
        }
        self.control("PUT", "/me/player/repeat?state=" + next)
    }

    @objc private func heartPressed() {
        guard let trackId = self.nowPlaying?.trackId else {
            return
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        let liked = self.isLiked
        VGSpotify.shared.request(liked ? "DELETE" : "PUT", "/me/tracks?ids=" + trackId, completion: { [weak self] status, _ in
            guard let self else {
                return
            }
            if status >= 200 && status < 300 {
                self.isLiked = !liked
                self.heartButton.setImage(UIImage(systemName: self.isLiked ? "heart.fill" : "heart", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22.0, weight: .semibold)), for: .normal)
            }
        })
    }

    @objc private func lyricsPressed() {
        self.lyricsMode = !self.lyricsMode
        self.lyricsButton.tintColor = self.lyricsMode ? .white : UIColor(white: 1.0, alpha: 0.8)
        self.currentLine = -2
        UIView.animate(withDuration: 0.3, animations: {
            self.viewDidLayoutSubviews()
        })
    }

    @objc private func lineTapped(_ recognizer: UITapGestureRecognizer) {
        guard let index = recognizer.view?.tag, index < self.lines.count, let time = self.lines[index].time else {
            return
        }
        self.control("PUT", "/me/player/seek?position_ms=\(Int(time * 1000.0))")
    }

    @objc private func progressTapped(_ recognizer: UITapGestureRecognizer) {
        guard let now = self.nowPlaying, self.progress.bounds.width > 0.0 else {
            return
        }
        let fraction = max(0.0, min(1.0, recognizer.location(in: self.progress).x / self.progress.bounds.width))
        self.control("PUT", "/me/player/seek?position_ms=\(Int(now.durationMs * Double(fraction)))")
    }

    private var skimTimer: Foundation.Timer?

    private func skim(_ recognizer: UILongPressGestureRecognizer, forward: Bool) {
        switch recognizer.state {
        case .began:
            self.skimTimer?.invalidate()
            let timer = Foundation.Timer(timeInterval: 0.5, repeats: true, block: { [weak self] _ in
                guard let self, let now = self.nowPlaying else {
                    return
                }
                let position = now.position(now: CACurrentMediaTime()) + (forward ? 5.0 : -5.0)
                self.control("PUT", "/me/player/seek?position_ms=\(Int(max(0.0, position) * 1000.0))")
            })
            RunLoop.main.add(timer, forMode: .common)
            self.skimTimer = timer
        case .ended, .cancelled, .failed:
            self.skimTimer?.invalidate()
            self.skimTimer = nil
        default:
            break
        }
    }

    @objc private func skimForward(_ recognizer: UILongPressGestureRecognizer) {
        self.skim(recognizer, forward: true)
    }

    @objc private func skimBack(_ recognizer: UILongPressGestureRecognizer) {
        self.skim(recognizer, forward: false)
    }

    @objc private func closePressed() {
        self.dismiss(animated: true)
    }

    private func updateMenu() {
        let open = UIAction(title: self.ru ? "Открыть в Spotify" : "Open in Spotify", image: UIImage(systemName: "arrow.up.forward.app"), handler: { [weak self] _ in
            let id = self?.nowPlaying?.trackId ?? ""
            if let url = URL(string: id.isEmpty ? "spotify:" : "spotify:track:" + id) {
                UIApplication.shared.open(url)
            }
        })
        let disconnect = UIAction(title: self.ru ? "Отключить Spotify" : "Disconnect Spotify", image: UIImage(systemName: "xmark.circle"), attributes: .destructive, handler: { [weak self] _ in
            VGSpotify.shared.disconnect()
            self?.dismiss(animated: true)
        })
        let close = UIAction(title: self.ru ? "Закрыть" : "Close", image: UIImage(systemName: "chevron.down"), handler: { [weak self] _ in
            self?.dismiss(animated: true)
        })
        self.moreButton.menu = UIMenu(children: [open, close, disconnect])
    }
}

/// Keeps the display link from holding the player.
private final class VGSpotifyLinkTarget: NSObject {
    private weak var controller: VGSpotifyPlayerController?

    init(_ controller: VGSpotifyPlayerController) {
        self.controller = controller
    }

    @objc func tick() {
        self.controller?.tick()
    }
}

// MARK: - Settings

final class VGSpotifySettingsController: UITableViewController, UITextFieldDelegate {
    private let ru = vgSpotifyRu()
    private let clientField = UITextField()
    private var accountName: String?
    private var busy = false

    init() {
        super.init(style: .insetGrouped)
        self.title = "Spotify"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.tableView.register(UITableViewCell.self, forCellReuseIdentifier: "c")
        self.clientField.placeholder = "Client ID"
        self.clientField.text = VGSpotify.shared.clientId
        self.clientField.autocorrectionType = .no
        self.clientField.autocapitalizationType = .none
        self.clientField.clearButtonMode = .whileEditing
        self.clientField.font = UIFont.monospacedSystemFont(ofSize: 15.0, weight: .regular)
        self.clientField.delegate = self
        self.clientField.addTarget(self, action: #selector(self.clientChanged), for: .editingChanged)
        if self.navigationController?.viewControllers.first === self {
            self.navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(self.donePressed))
        }
        self.loadAccount()
    }

    @objc private func donePressed() {
        self.dismiss(animated: true)
    }

    @objc private func clientChanged() {
        VGSpotify.shared.clientId = self.clientField.text ?? ""
    }

    func textFieldShouldReturn(_ textField: UITextField) -> Bool {
        textField.resignFirstResponder()
        return true
    }

    private func loadAccount() {
        guard VGSpotify.shared.isConnected else {
            self.accountName = nil
            self.tableView.reloadData()
            return
        }
        VGSpotify.shared.request("GET", "/me", completion: { [weak self] _, json in
            guard let self else {
                return
            }
            let root = json as? [String: Any]
            self.accountName = (root?["display_name"] as? String) ?? (root?["id"] as? String)
            self.tableView.reloadData()
        })
    }

    override func numberOfSections(in tableView: UITableView) -> Int {
        return 3
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch section {
        case 0:
            return 2
        case 1:
            return 1
        default:
            return 3
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0:
            return self.ru ? "Подключение" : "Connection"
        case 1:
            return nil
        default:
            return self.ru ? "Как настроить" : "How to set up"
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0:
            if VGSpotify.shared.isConnected {
                return (self.ru ? "Подключено" : "Connected") + (self.accountName.map { ": " + $0 } ?? "") + (self.ru ? ". Управление музыкой (пауза, следующая, перемотка) Spotify даёт только с Premium." : ". Spotify allows playback control (pause, next, seek) only with Premium.")
            }
            return self.ru ? "Вход идёт на странице самого Spotify, ключи остаются только на этом телефоне." : "Sign-in is on Spotify's own page; the keys stay on this phone only."
        case 2:
            return self.ru ? "1. Открой developer.spotify.com/dashboard и создай приложение (Create app).\n2. Отметь Web API, в Redirect URIs добавь адрес ниже.\n3. Пока приложение в режиме разработки, добавь свой аккаунт Spotify в User Management.\n4. Скопируй Client ID (32 знака) и вставь его выше, затем «Подключить»." : "1. Open developer.spotify.com/dashboard and create an app.\n2. Tick Web API and add the address below to Redirect URIs.\n3. While the app is in development mode, add your Spotify account under User Management.\n4. Copy the Client ID (32 characters), paste it above and tap Connect."
        default:
            return nil
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.textLabel?.textColor = .label
        switch (indexPath.section, indexPath.row) {
        case (0, 0):
            self.clientField.frame = cell.contentView.bounds.insetBy(dx: 16.0, dy: 0.0)
            self.clientField.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            cell.contentView.addSubview(self.clientField)
            cell.selectionStyle = .none
        case (0, 1):
            if VGSpotify.shared.isConnected {
                cell.textLabel?.text = self.ru ? "Отключить" : "Disconnect"
                cell.textLabel?.textColor = .systemRed
            } else {
                cell.textLabel?.text = self.busy ? (self.ru ? "Подключаю…" : "Connecting…") : (self.ru ? "Подключить" : "Connect")
                cell.textLabel?.textColor = .systemGreen
            }
        case (1, 0):
            cell.textLabel?.text = self.ru ? "Открыть плеер Spotify" : "Open the Spotify player"
            cell.imageView?.image = UIImage(systemName: "play.circle")
            cell.accessoryType = .disclosureIndicator
        case (2, 0):
            cell.textLabel?.text = "Redirect URI"
            cell.detailTextLabel?.text = vgSpotifyRedirect
            cell.imageView?.image = UIImage(systemName: "doc.on.doc")
        case (2, 1):
            cell.textLabel?.text = "Bundle ID"
            cell.detailTextLabel?.text = Bundle.main.bundleIdentifier ?? ""
            cell.imageView?.image = UIImage(systemName: "doc.on.doc")
        default:
            cell.textLabel?.text = self.ru ? "Открыть developer.spotify.com" : "Open developer.spotify.com"
            cell.imageView?.image = UIImage(systemName: "safari")
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        switch (indexPath.section, indexPath.row) {
        case (0, 1):
            if VGSpotify.shared.isConnected {
                VGSpotify.shared.disconnect()
                self.loadAccount()
                return
            }
            self.clientField.resignFirstResponder()
            VGSpotify.shared.clientId = self.clientField.text ?? ""
            self.busy = true
            self.tableView.reloadData()
            VGSpotify.shared.connect(from: self.view.window, completion: { [weak self] error in
                guard let self else {
                    return
                }
                self.busy = false
                if let error {
                    let alert = UIAlertController(title: "Spotify", message: error, preferredStyle: .alert)
                    alert.addAction(UIAlertAction(title: "OK", style: .default))
                    self.present(alert, animated: true)
                }
                self.loadAccount()
            })
        case (1, 0):
            let player = VGSpotifyPlayerController()
            player.modalPresentationStyle = .fullScreen
            self.present(player, animated: true)
        case (2, 0):
            UIPasteboard.general.string = vgSpotifyRedirect
        case (2, 1):
            UIPasteboard.general.string = Bundle.main.bundleIdentifier ?? ""
        case (2, 2):
            if let url = URL(string: "https://developer.spotify.com/dashboard") {
                UIApplication.shared.open(url)
            }
        default:
            break
        }
    }
}

/// Called once at start: VGRAM → Spotify opens the settings, or the player when Spotify is connected already.
func vgRegisterSpotify() {
    if VGUIHooks.openSpotify != nil {
        return
    }
    VGUIHooks.openSpotify = { _, controller in
        let host = vgTopViewController() ?? controller
        host?.present(UINavigationController(rootViewController: VGSpotifySettingsController()), animated: true)
    }
}

func vgBioSpotifySignal(accountId: Int64) -> Signal<AyuGramBioNowPlayingTrack?, NoError> {
    return Signal { subscriber in
        var live = true
        var busy = false
        func poll() {
            guard live, !busy else { return }
            guard AyuGramBioNowPlayingStore.shared.config(accountId: accountId).enabled, VGSpotify.shared.isConnected else {
                subscriber.putNext(nil)
                return
            }
            busy = true
            VGSpotify.shared.request("GET", "/me/player/currently-playing") { _, json in
                busy = false
                guard live else { return }
                if let now = vgParseNowPlaying(json), now.isPlaying, !now.title.isEmpty {
                    subscriber.putNext(AyuGramBioNowPlayingTrack(title: now.title, artist: now.artist))
                } else {
                    subscriber.putNext(nil)
                }
            }
        }
        subscriber.putNext(nil)
        poll()
        let timer = SwiftSignalKit.Timer(timeout: 30, repeat: true, completion: poll, queue: .mainQueue())
        timer.start()
        return ActionDisposable {
            timer.invalidate()
            Queue.mainQueue().async { live = false }
        }
    }
}
