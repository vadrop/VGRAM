import Foundation
import TelegramCore

// MARK: VGram — forward counter next to the views of channel posts (from BananaGram).
public func vgForwardCountOf(_ message: EngineMessage) -> Int? {
    guard UserDefaults.standard.bool(forKey: "vadogram.forwardCounter") else {
        return nil
    }
    for attribute in message.attributes {
        if let attribute = attribute as? ForwardCountMessageAttribute {
            return attribute.count
        }
    }
    return nil
}
