import SGSimpleSettings
import Foundation
import Postbox
import SwiftSignalKit

private let sgDismissedSuggestionsPromise = ValuePromise<Set<String>>(Set())
private var sgDismissedSuggestions = Set<String>() {
    didSet { sgDismissedSuggestionsPromise.set(sgDismissedSuggestions) }
}

/// VGRAM notices are local and open only the official channel on a deliberate tap.
/// There is no automatic membership change, message-read or view-count operation.
public let vgOfficialNewsChannelUsername = "VGRAM_iOS"
public let vgOfficialNewsChannelURL = "https://t.me/" + vgOfficialNewsChannelUsername
public let vgChannelNewsSuggestionIdPrefix = "vgram-channel-news:"
private let vgChannelNewsEnabled = ValuePromise<Bool>(VadoGramSettings.updateCheck, ignoreRepeated: true)
private let vgChannelNewsDismissed = ValuePromise<String?>(nil)

public func dismissSGProvidedSuggestion(suggestionId: String) {
    if suggestionId.hasPrefix(vgChannelNewsSuggestionIdPrefix) {
        let fields = suggestionId.dropFirst(vgChannelNewsSuggestionIdPrefix.count).split(separator: ":")
        guard fields.count == 3, let account = Int64(fields[0]), let channel = Int64(fields[1]),
              let post = Int32(fields[2]), var state = VGChannelNewsState.load(account: account) else { return }
        state.dismiss(channel: channel, message: post)
        state.save(account: account)
        vgChannelNewsDismissed.set(suggestionId)
        return
    }
    sgDismissedSuggestions.insert(suggestionId)
    SGSimpleSettings.shared.dismissedSGSuggestions.append(suggestionId)
}

public func vgRefreshUpdateSuggestion() {
    vgChannelNewsEnabled.set(VadoGramSettings.updateCheck)
}

private func vgChannelNewsSuggestion(account: Int64) -> [String: Any]? {
    guard VadoGramSettings.updateCheck, let state = VGChannelNewsState.load(account: account),
          let post = state.pending else { return nil }
    let ru = Locale.preferredLanguages.first?.hasPrefix("ru") == true
    return [
        "id": vgChannelNewsSuggestionIdPrefix + "\(account):\(state.channel):\(post)",
        "type": "SG_URL",
        "title": ru ? "В канале VGRAM новая публикация" : "New post in the VGRAM channel",
        "text": ru ? "Открыть официальный канал @VGRAM_iOS" : "Open the official @VGRAM_iOS channel",
        "url": vgOfficialNewsChannelURL,
        "need_auth": false,
        "permanent": true
    ]
}

public func getSGProvidedSuggestions(account: Account, applicationIsActive: Signal<Bool, NoError>) -> Signal<Data?, NoError> {
    let key: PostboxViewKey = .preferences(keys: Set([PreferencesKeys.appConfiguration]))
    let accountId = account.id.int64
    // Backups/reset can change the underlying preference without the settings
    // screen's explicit callback. Re-read the one boolean and deduplicate so
    // unrelated defaults writes never restart a channel poll.
    let defaultsChanged = Signal<Bool, NoError> { subscriber in
        let observer = NotificationCenter.default.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            subscriber.putNext(VadoGramSettings.updateCheck)
        }
        subscriber.putNext(VadoGramSettings.updateCheck)
        return ActionDisposable { NotificationCenter.default.removeObserver(observer) }
    }
    let enabledSignal = combineLatest(defaultsChanged |> distinctUntilChanged, vgChannelNewsEnabled.get())
    |> map { _, _ in VadoGramSettings.updateCheck }
    |> distinctUntilChanged
    let ticks = combineLatest(applicationIsActive |> distinctUntilChanged, enabledSignal)
    |> mapToSignal { active, enabled -> Signal<Bool, NoError> in
        if active && enabled {
            return Signal<Bool, NoError> { subscriber in
                let poller = VGChannelNewsPoller(account: account, changed: { subscriber.putNext(true) })
                poller.start()
                return ActionDisposable {
                    if Queue.mainQueue().isCurrent() { poller.stop() } else { Queue.mainQueue().async { poller.stop() } }
                }
            } |> runOn(Queue.mainQueue())
        }
        return .single(true)
    }

    return combineLatest(account.postbox.combinedView(keys: [key]), sgDismissedSuggestionsPromise.get(), ticks, vgChannelNewsDismissed.get())
    |> map { views, dismissedSuggestionsValue, _, _ -> Data? in
        let appConfiguration = (views.views[key] as? PreferencesView)?.values[PreferencesKeys.appConfiguration]?.get(AppConfiguration.self)

        func parseAnnouncements(from string: String?) -> [[String: Any]] {
            guard let string, let data = string.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data, options: []), let array = json as? [[String: Any]] else {
                return []
            }
            return array
        }

        let ghSuggestions = parseAnnouncements(from: appConfiguration?.sgGHSettings.announcementsData)
        let webSuggestions = parseAnnouncements(from: appConfiguration?.sgWebSettings.global.announcementsData)
        let local = vgChannelNewsSuggestion(account: accountId).map { [$0] } ?? []
        let ordinarySuggestions = (ghSuggestions + webSuggestions).filter { suggestion in
            guard let id = suggestion["id"] as? String else { return true }
            // VGRAM notices come exclusively from the official local poller.
            if id.hasPrefix(vgChannelNewsSuggestionIdPrefix) || id.hasPrefix("vgram-update-") { return false }
            return !dismissedSuggestionsValue.contains(id) && !SGSimpleSettings.shared.dismissedSGSuggestions.contains(id)
        }

        return try? JSONSerialization.data(withJSONObject: local + ordinarySuggestions, options: [.sortedKeys])
    }
    |> distinctUntilChanged
}

/// Polls only while the owning account/application is active. Dedicated read-only
/// Engine lookup (resolve public username, then a few recent IDs to skip service events).
/// All timer/lease state is bounded and serialized on the main queue.
private final class VGChannelNewsPoller {
    private struct Gate {
        var token: UUID?
        var lastStart: Double = -300
        var retryAfter: Double = 0
        var failures = 0
    }
    private static var gates: [Int64: Gate] = [:]
    private let account: Account
    private let changed: () -> Void
    private let request = MetaDisposable()
    private var timer: SwiftSignalKit.Timer?
    private var token: UUID?
    private var stopped = false

    init(account: Account, changed: @escaping () -> Void) {
        self.account = account
        self.changed = changed
    }

    func start() {
        changed()
        poll()
    }

    func stop() {
        guard !stopped else { return }
        stopped = true
        timer?.invalidate()
        timer = nil
        request.dispose()
        if let token, Self.gates[account.id.int64]?.token == token {
            Self.gates[account.id.int64]?.token = nil
        }
        self.token = nil
    }

    private func schedule(_ after: Double) {
        timer?.invalidate()
        timer = SwiftSignalKit.Timer(timeout: max(0.25, after), repeat: false, completion: { [weak self] in self?.poll() }, queue: .mainQueue())
        timer?.start()
    }

    private struct Observation {
        let channel: Int64
        let latest: Int32
    }

    private func poll() {
        guard !stopped, VadoGramSettings.updateCheck else { return }
        let key = account.id.int64
        let now = ProcessInfo.processInfo.systemUptime
        var gate = Self.gates[key] ?? Gate()
        if gate.token != nil {
            schedule(30)
            return
        }
        let delay = max(gate.lastStart + 30, gate.retryAfter) - now
        guard delay <= 0 else {
            schedule(delay)
            return
        }
        let token = UUID()
        gate.token = token
        gate.lastStart = now
        Self.gates[key] = gate
        self.token = token

        let engine = TelegramEngine(account: account)
        let result = engine.peers.resolvePeerByName(name: vgOfficialNewsChannelUsername, referrer: nil, ageLimit: 0)
        |> mapToSignal { result -> Signal<Observation?, NoError> in
            guard case let .result(peer) = result else { return .complete() }
            guard let peer, case let .channel(channel) = peer, case .broadcast = channel.info,
                  channel.username?.lowercased() == vgOfficialNewsChannelUsername.lowercased() ||
                  channel.usernames.contains(where: { $0.isActive && $0.username.lowercased() == vgOfficialNewsChannelUsername.lowercased() }) else { return .single(nil) }
            return engine.messages.searchMessages(location: .peer(peerId: peer.id, fromId: nil, tags: nil, reactions: nil, threadId: nil, minDate: nil, maxDate: nil), query: "", state: nil, limit: 3)
            |> map { result, _ -> Observation? in
                // The Engine queries public getHistory for this exact channel; only ID is kept.
                guard let latest = result.messages.filter({ $0.id.peerId == peer.id && $0.id.namespace == Namespaces.Message.Cloud && !$0.media.contains(where: { $0 is TelegramMediaAction }) }).map({ $0.id.id }).max(), latest > 0 else { return nil }
                return Observation(channel: peer.id.toInt64(), latest: latest)
            }
        }
        |> take(1)
        |> timeout(20, queue: .mainQueue(), alternate: .single(nil))
        |> deliverOnMainQueue
        request.set(result.start(next: { [weak self] observation in
            guard let self, !self.stopped, self.token == token else { return }
            self.finish(token: token, observation: observation)
        }, completed: { [weak self] in
            guard let self, !self.stopped, self.token == token else { return }
            self.finish(token: token, observation: nil)
        }))
    }

    private func finish(token: UUID, observation: Observation?) {
        let key = account.id.int64
        guard var gate = Self.gates[key], gate.token == token else { return }
        self.token = nil
        gate.token = nil
        if let observation, VadoGramSettings.updateCheck {
            let previous = VGChannelNewsState.load(account: key)
            if let next = VGChannelNewsState.observed(previous: previous, channel: observation.channel, latest: observation.latest), next != previous {
                next.save(account: key)
            }
            gate.failures = 0
            gate.retryAfter = 0
            Self.gates[key] = gate
            changed()
            schedule(300)
        } else {
            gate.failures = min(3, gate.failures + 1)
            let backoff = 300.0 * pow(2.0, Double(gate.failures - 1))
            gate.retryAfter = ProcessInfo.processInfo.systemUptime + backoff
            Self.gates[key] = gate
            changed()
            schedule(backoff)
        }
    }
}
