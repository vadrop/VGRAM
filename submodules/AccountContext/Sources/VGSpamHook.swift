// MARK: VGram — item 245: «Спам» from a sticker's long-press menu. The sending itself lives in TelegramUI (VGramSpam.swift).
import Foundation
import TelegramCore

public enum VGSpamHook {
    /// Asks how many times and starts sending the sticker to the chat. Set by TelegramUI.
    public static var startSticker: ((AccountContext, EnginePeer.Id, Int64?, FileMediaReference) -> Void)?
}
