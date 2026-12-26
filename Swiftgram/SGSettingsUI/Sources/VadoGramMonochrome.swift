// MARK: VadoGram — black-and-white look for every mod screen: switches, accents and row icons.
import Foundation
import UIKit
import Display
import TelegramPresentationData
import SGSimpleSettings

private var vadoGramMonochromeCache: (source: PresentationTheme, result: PresentationTheme)?

/// The same presentation data with a monochrome accent: black on light themes, white on dark ones.
public func vadoGramMonochrome(_ presentationData: PresentationData) -> PresentationData {
    let theme = presentationData.theme
    if let cache = vadoGramMonochromeCache, cache.source === theme {
        return presentationData.withUpdated(theme: cache.result)
    }
    let dark = theme.overallDarkAppearance
    let accent = UIColor(white: dark ? 1 : 0, alpha: 1)
    let surface = UIColor(white: dark ? 0 : 0.95, alpha: 1)
    let panel = UIColor(white: dark ? 0.11 : 1, alpha: 1)
    let switchTint = UIColor(white: dark ? 0.95 : 0.12, alpha: 1)
    let switchColors = theme.list.itemSwitchColors.withUpdated(handleColor: dark ? .black : .white, contentColor:switchTint, positiveColor:switchTint)
    let list = theme.list.withUpdated(blocksBackgroundColor:surface, modalBlocksBackgroundColor:surface, itemAccentColor:accent,
        itemBlocksBackgroundColor:panel, itemModalBlocksBackgroundColor:panel, itemBlocksSeparatorColor:UIColor(white:dark ? 1 : 0, alpha:dark ? 0.10 : 0.12),
        disclosureArrowColor:theme.list.itemSecondaryTextColor, sectionHeaderTextColor:theme.list.itemSecondaryTextColor, itemSwitchColors:switchColors)
    let navigationBar = theme.rootController.navigationBar.withUpdated(buttonColor:accent, accentTextColor:accent,
        blurredBackgroundColor:surface.withAlphaComponent(0.82),opaqueBackgroundColor:surface,separatorColor:.clear)
    let rootController = theme.rootController.withUpdated(navigationBar: navigationBar)
    let result = PresentationTheme(name: theme.name, index: theme.index, referenceTheme: theme.referenceTheme, overallDarkAppearance: theme.overallDarkAppearance, intro: theme.intro, passcode: theme.passcode, rootController: rootController, list: list, chatList: theme.chatList, chat: theme.chat, actionSheet: theme.actionSheet, contextMenu: theme.contextMenu, inAppNotification: theme.inAppNotification, chart: theme.chart, preview: theme.preview)
    vadoGramMonochromeCache = (theme, result)
    return presentationData.withUpdated(theme: result)
}

/// SF Symbols share a common optical size without a colored tile.
public func vadoGramIcon(_ symbol: String, dark: Bool) -> UIImage? {
    vadoGramPlainIcon(symbol, color: UIColor(white: dark ? 0.92 : 0.16, alpha: 1))
}

// MARK: VGram — a plain line icon in the text colour, no plate behind it (AorusGram-style menu)
private var vadoGramPlainIconCache: [String: UIImage] = [:]

public func vadoGramPlainIcon(_ symbol: String, color: UIColor) -> UIImage? {
    let key = symbol + "|" + color.description
    if let image = vadoGramPlainIconCache[key] {
        return image
    }
    let configuration = UIImage.SymbolConfiguration(pointSize: 21.0, weight: .regular)
    guard let glyph = symbol == "vg.ghost" ? vgGhostGlyph(side: 26.0, color: color, filled: false) : UIImage(systemName: symbol, withConfiguration: configuration)?.withTintColor(color, renderingMode: .alwaysOriginal) else { // MARK: VGram — item 257
        return nil
    }
    let size = CGSize(width: 30.0, height: 30.0)
    let renderer = UIGraphicsImageRenderer(size: size)
    let image = renderer.image { _ in
        let glyphSize = glyph.size
        let scale = min(1.0, min(size.width / glyphSize.width, size.height / glyphSize.height))
        let drawSize = CGSize(width: glyphSize.width * scale, height: glyphSize.height * scale)
        glyph.draw(in: CGRect(x: floor((size.width - drawSize.width) / 2.0), y: floor((size.height - drawSize.height) / 2.0), width: drawSize.width, height: drawSize.height))
    }
    vadoGramPlainIconCache[key] = image
    return image
}
