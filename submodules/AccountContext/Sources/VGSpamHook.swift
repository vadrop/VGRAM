// MARK: VGram — item 245: «Спам» from a sticker's long-press menu. The sending itself lives in TelegramUI (VGramSpam.swift).
import Foundation
import UIKit
import Display
import TelegramCore

public enum VGSpamHook {
    /// Asks how many times and starts sending the sticker to the chat. Set by TelegramUI.
    public static var startSticker: ((AccountContext, EnginePeer.Id, Int64?, FileMediaReference) -> Void)?
    /// MARK: VGRAM — item 278: «Спам» from a message's menu: the message (photo, video, round, GIF, voice, file, text)
    /// is sent again and again as a copy without «Переслано». Set by TelegramUI.
    public static var startMessage: ((AccountContext, EnginePeer.Id, Int64?, EngineMessage.Id) -> Void)?
}

// MARK: VGram — item 256: «Изменить вкладки» in the tab bar's menu opens VGRAM → Tab bar. Set by TelegramUI.
public enum VGUIHooks {
    public static var openTabBarSettings: ((AccountContext) -> Void)?
    /// MARK: VGRAM — item 270: the Spotify screen (settings and player), opened from the VGRAM hub
    public static var openSpotify: ((AccountContext, UIViewController?) -> Void)?
    /// MARK: VGRAM — item 289: the mod's menu, for Telegram's hidden settings (10 taps on «Настройки»)
    public static var makeModHub: ((AccountContext) -> ViewController)?
    public static var makeModVisibilityExceptions: ((AccountContext) -> ViewController)?
}
