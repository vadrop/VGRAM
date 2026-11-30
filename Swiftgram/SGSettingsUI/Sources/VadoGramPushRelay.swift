// MARK: VadoGram — notifications through Bark (adapted from the AyuGram iOS push relay by mapix, GPL-2.0).
//
// A sideloaded VadoGram gets no Apple push notifications from Telegram: Telegram's push key only
// works for the official app. So every logged-in account registers a Telegram Web Push
// subscription whose endpoint is a server the user picks (the worker in bark/server). The endpoint
// carries this device's web push keys and the Bark key; the server decrypts each push and shows
// it through the Bark app. Off by default.
import Foundation
import UIKit
import CryptoKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import PromptUI
import SGSimpleSettings
import SGStrings

enum VadoGramPushRelay {
    private static let enabledKey = "vadogram.bark.enabled"
    private static let serverKey = "vadogram.bark.server"
    private static let barkKeyKey = "vadogram.bark.key"
    private static let hideTextKey = "vadogram.bark.hideText"
    private static let keysKey = "vadogram.bark.webPushKeys"
    private static let subscriptionKey = "vadogram.bark.subscription"

    static var enabled: Bool {
        get { return UserDefaults.standard.bool(forKey: enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: enabledKey) }
    }

    static var server: String {
        get { return UserDefaults.standard.string(forKey: serverKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: serverKey) }
    }

    static var barkKey: String {
        get { return UserDefaults.standard.string(forKey: barkKeyKey) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: barkKeyKey) }
    }

    static var hideText: Bool {
        get { return UserDefaults.standard.bool(forKey: hideTextKey) }
        set { UserDefaults.standard.set(newValue, forKey: hideTextKey) }
    }

    /// "https://host" from whatever was typed: a bare host, a full address, a trailing slash.
    static func normalizedServer(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            return ""
        }
        if !text.lowercased().hasPrefix("https://") && !text.contains("://") {
            text = "https://" + text
        }
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", let host = url.host, host.contains(".") else {
            return nil
        }
        var result = "https://" + host.lowercased()
        if let port = url.port {
            result += ":\(port)"
        }
        let path = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !path.isEmpty {
            result += "/" + path
        }
        return result
    }

    /// The key from whatever the Bark app lets you copy: the key itself or a link such as
    /// https://server/KEY/text. Returns "" for empty input and nil when no key is found.
    static func parseBarkKey(_ input: String) -> String? {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            return ""
        }
        var candidates: [String] = []
        if let url = URL(string: text), url.scheme != nil {
            candidates = url.path.split(separator: "/").map(String.init)
        } else {
            candidates = [text.trimmingCharacters(in: CharacterSet(charactersIn: "/"))]
        }
        return candidates.first(where: { key in
            return key.count >= 8 && key.count <= 64 && key.unicodeScalars.allSatisfy({ $0.isASCII && CharacterSet.alphanumerics.contains($0) })
        })
    }

    /// Private key d (32) | public key (65, uncompressed) | auth secret (16), made once per install.
    private static func webPushKeys() -> Data {
        if let keys = UserDefaults.standard.data(forKey: keysKey), keys.count == 113 {
            return keys
        }
        let privateKey = P256.KeyAgreement.PrivateKey()
        let auth = SymmetricKey(size: .init(bitCount: 128)).withUnsafeBytes { Data($0) }
        let keys = privateKey.rawRepresentation + privateKey.publicKey.x963Representation + auth
        UserDefaults.standard.set(keys, forKey: keysKey)
        return keys
    }

    private static func base64url(_ data: Data) -> String {
        return data.base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }

    /// The subscription JSON for the current settings, or nil when notifications through Bark are off.
    private static func currentSubscription() -> String? {
        guard self.enabled, !self.server.isEmpty, !self.barkKey.isEmpty else {
            return nil
        }
        let keys = webPushKeys()
        let endpoint = self.server + "/vadogram/" + base64url(keys + Data(self.barkKey.utf8)) + (self.hideText ? "?h=1" : "")
        let json: [String: Any] = ["endpoint": endpoint, "keys": ["p256dh": base64url(keys.subdata(in: 32 ..< 97)), "auth": base64url(keys.subdata(in: 97 ..< 113))]]
        guard let data = try? JSONSerialization.data(withJSONObject: json, options: [.sortedKeys, .withoutEscapingSlashes]) else {
            return nil
        }
        return String(decoding: data, as: UTF8.self)
    }

    private static func engines(context: AccountContext) -> Signal<[TelegramEngine], NoError> {
        return context.sharedContext.activeAccountContexts
        |> take(1)
        |> map { _, accounts, _ in
            return accounts.map { $0.1.engine }
        }
    }

    /// Unsubscribes the previous subscription and subscribes every logged-in account with the current
    /// settings. Completes with Telegram's error, if any.
    static func apply(context: AccountContext, completion: ((String?) -> Void)? = nil) {
        let previous = UserDefaults.standard.string(forKey: subscriptionKey)
        let current = currentSubscription()
        if let current {
            UserDefaults.standard.set(current, forKey: subscriptionKey)
        } else {
            UserDefaults.standard.removeObject(forKey: subscriptionKey)
        }
        let _ = (engines(context: context)
        |> mapToSignal { engines -> Signal<String?, NoError> in
            if engines.isEmpty {
                return .single(nil)
            }
            return combineLatest(engines.map { engine -> Signal<String?, NoError> in
                var request: Signal<String?, NoError> = .single(nil)
                if let previous, previous != current {
                    request = engine.vadoGramUnregisterWebPush(subscription: previous)
                    |> take(1)
                    |> map { _ -> String? in
                        return nil
                    }
                }
                if let current {
                    request = request
                    |> take(1)
                    |> mapToSignal { _ -> Signal<String?, NoError> in
                        return engine.vadoGramRegisterWebPush(subscription: current)
                    }
                }
                return request |> take(1)
            })
            |> map { errors -> String? in
                return errors.compactMap { $0 }.first
            }
        }
        |> take(1)
        |> deliverOnMainQueue).startStandalone(next: { error in
            completion?(error)
        })
    }

    /// Called at launch: keeps the subscription registered for every account (new logins included).
    static func renew(context: AccountContext) {
        if currentSubscription() != nil || UserDefaults.standard.string(forKey: subscriptionKey) != nil {
            apply(context: context)
        }
    }

    /// Asks the server for a test notification.
    static func sendTest(completion: @escaping (Bool) -> Void) {
        guard !self.server.isEmpty, !self.barkKey.isEmpty, let key = self.barkKey.addingPercentEncoding(withAllowedCharacters: .alphanumerics), let url = URL(string: self.server + "/vadogram-test/" + key) else {
            completion(false)
            return
        }
        URLSession.shared.dataTask(with: url, completionHandler: { _, response, _ in
            let ok = (response as? HTTPURLResponse)?.statusCode == 200
            DispatchQueue.main.async {
                completion(ok)
            }
        }).resume()
    }
}

public func vadoGramNotificationsSettingsController(context: AccountContext) -> ViewController {
    return vadoGramListController(context: context, title: { locale in
        return i18n("VadoGram.Bark.Title", locale)
    }, sections: { locale in
        let server = VadoGramPushRelay.server
        let key = VadoGramPushRelay.barkKey
        return [
            VadoGramListSection([
                .link(id: "howto", title: i18n("VadoGram.Bark.HowTo", locale), label: ""),
                .toggle(id: "enabled", title: i18n("VadoGram.Bark.Enabled", locale), value: VadoGramPushRelay.enabled),
                .footer(i18n("VadoGram.Bark.Info", locale))
            ]),
            VadoGramListSection([
                .link(id: "server", title: i18n("VadoGram.Bark.Server", locale), label: server.isEmpty ? i18n("VadoGram.Bark.NotSet", locale) : (URL(string: server)?.host ?? server)),
                .link(id: "key", title: i18n("VadoGram.Bark.Key", locale), label: key.isEmpty ? i18n("VadoGram.Bark.NotSet", locale) : String(key.prefix(4)) + "…"),
                .toggle(id: "hideText", title: i18n("VadoGram.Bark.HideText", locale), value: VadoGramPushRelay.hideText),
                .footer(i18n("VadoGram.Bark.HideText.Info", locale))
            ]),
            VadoGramListSection([
                .link(id: "test", title: i18n("VadoGram.Bark.Test", locale), label: ""),
                .link(id: "getBark", title: i18n("VadoGram.Bark.GetApp", locale), label: "")
            ])
        ]
    }, tap: { id, controller in
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let present: (ViewController) -> Void = { next in
            controller?.present(next, in: .window(.root))
        }
        let alert: (String) -> Void = { text in
            present(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})]))
        }
        switch id {
        case "howto":
            present(textAlertController(context: context, title: i18n("VadoGram.Bark.HowTo", locale), text: i18n("VadoGram.Bark.HowToText", locale), actions: [
                TextAlertAction(type: .genericAction, title: i18n("VadoGram.Bark.GetApp", locale), action: {
                    context.sharedContext.applicationBindings.openUrl("https://apps.apple.com/app/id1403753865")
                }),
                TextAlertAction(type: .defaultAction, title: data.strings.Common_OK, action: {})
            ]))
        case "server":
            present(promptController(context: context, text: i18n("VadoGram.Bark.ServerPrompt", locale), value: VadoGramPushRelay.server, placeholder: "https://…workers.dev", characterLimit: 200, apply: { value in
                guard let value else {
                    return
                }
                guard let server = VadoGramPushRelay.normalizedServer(value) else {
                    alert(i18n("VadoGram.Bark.BadServer", locale))
                    return
                }
                VadoGramPushRelay.server = server
                VadoGramPushRelay.apply(context: context)
                vadoGramNotifySettingsChanged()
            }))
        case "key":
            present(promptController(context: context, text: i18n("VadoGram.Bark.KeyPrompt", locale), value: VadoGramPushRelay.barkKey, placeholder: "", characterLimit: 400, apply: { value in
                guard let value else {
                    return
                }
                guard let key = VadoGramPushRelay.parseBarkKey(value) else {
                    alert(i18n("VadoGram.Bark.BadKey", locale))
                    return
                }
                VadoGramPushRelay.barkKey = key
                VadoGramPushRelay.apply(context: context)
                vadoGramNotifySettingsChanged()
            }))
        case "test":
            VadoGramPushRelay.sendTest(completion: { ok in
                alert(i18n(ok ? "VadoGram.Bark.TestSent" : "VadoGram.Bark.TestFailed", locale))
            })
        case "getBark":
            if let url = URL(string: "https://apps.apple.com/app/id1403753865") {
                context.sharedContext.applicationBindings.openUrl(url.absoluteString)
            }
        default:
            break
        }
    }, toggle: { id, value in
        switch id {
        case "enabled":
            VadoGramPushRelay.enabled = value
        case "hideText":
            VadoGramPushRelay.hideText = value
        default:
            break
        }
        VadoGramPushRelay.apply(context: context)
        vadoGramNotifySettingsChanged()
    })
}
