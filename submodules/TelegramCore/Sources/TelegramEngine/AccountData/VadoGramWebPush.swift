// MARK: VadoGram — Telegram Web Push subscriptions for notifications through Bark
// (adapted from AyuGram iOS by mapix, GPL-2.0).
import Foundation
import SwiftSignalKit
import MtProtoKit
internal import TelegramApi

public extension TelegramEngine {
    /// Registers a Telegram Web Push subscription (token type 10). Returns nil on success, else the server's error.
    func vadoGramRegisterWebPush(subscription: String) -> Signal<String?, NoError> {
        return self.account.network.request(Api.functions.account.registerDevice(flags: 0, tokenType: 10, token: subscription, appSandbox: .boolFalse, secret: Buffer(data: Data()), otherUids: []))
        |> map { _ -> String? in
            return nil
        }
        |> `catch` { error -> Signal<String?, NoError> in
            return .single(error.errorDescription)
        }
    }

    /// Emits once the server has answered, whatever the answer.
    func vadoGramUnregisterWebPush(subscription: String) -> Signal<Void, NoError> {
        return self.account.network.request(Api.functions.account.unregisterDevice(tokenType: 10, token: subscription, otherUids: []))
        |> `catch` { _ -> Signal<Api.Bool, NoError> in
            return .single(.boolFalse)
        }
        |> map { _ -> Void in
            return Void()
        }
    }
}
