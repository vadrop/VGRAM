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
    let chosen = UserDefaults.standard.string(forKey:"vadogram.gradientTheme").flatMap { UInt32($0,radix:16) } != nil
    let accent = chosen ? theme.list.itemAccentColor : UIColor(white:dark ? 0.96 : 0.10,alpha:1)
    let surface = chosen ? theme.list.blocksBackgroundColor : UIColor(rgb: dark ? 0x090909 : 0xf1f1f1)
    let panel = chosen ? theme.list.itemBlocksBackgroundColor : UIColor(rgb: dark ? 0x171717 : 0xffffff)
    let switchTint: UIColor = dark ? .white : .black
    let switchColors = theme.list.itemSwitchColors.withUpdated(handleColor: dark ? .black : .white, contentColor:switchTint, positiveColor:switchTint)
    let list = theme.list.withUpdated(blocksBackgroundColor:surface, modalBlocksBackgroundColor:surface, itemAccentColor:accent,
        itemBlocksBackgroundColor:panel, itemModalBlocksBackgroundColor:panel, itemBlocksSeparatorColor:theme.list.itemBlocksSeparatorColor,
        disclosureArrowColor:accent, sectionHeaderTextColor:theme.list.itemSecondaryTextColor, itemSwitchColors:switchColors)
    let navigationBar = theme.rootController.navigationBar.withUpdated(buttonColor:accent, accentTextColor:accent,
        blurredBackgroundColor:surface.withAlphaComponent(0.82),opaqueBackgroundColor:surface,separatorColor:.clear)
    let rootController = theme.rootController.withUpdated(navigationBar: navigationBar)
    let result = PresentationTheme(name: theme.name, index: theme.index, referenceTheme: theme.referenceTheme, overallDarkAppearance: theme.overallDarkAppearance, intro: theme.intro, passcode: theme.passcode, rootController: rootController, list: list, chatList: theme.chatList, chat: theme.chat, actionSheet: theme.actionSheet, contextMenu: theme.contextMenu, inAppNotification: theme.inAppNotification, chart: theme.chart, preview: theme.preview)
    vadoGramMonochromeCache = (theme, result)
    return presentationData.withUpdated(theme: result)
}

private var vadoGramIconCache: [String: UIImage] = [:]

/// A 30 pt settings icon: an SF Symbol on a rounded square, black and white (inverted on dark themes).
public func vadoGramIcon(_ symbol: String, dark: Bool) -> UIImage? {
    let key = symbol + (dark ? "|d" : "|l") + String(VGQuartz.color) + String(VGQuartz.enabled)
    if let image = vadoGramIconCache[key] {
        return image
    }
    let background: UIColor = VGQuartz.enabled ? VGQuartz.tint(VGQuartz.color, dark:dark) : (dark ? .white : .black)
    let foreground: UIColor = dark ? .black : .white
    let configuration = UIImage.SymbolConfiguration(pointSize: 15.0, weight: .semibold)
    let glyph = symbol == "vg.ghost" ? vgGhostGlyph(side: 22.0, color: foreground, filled: true) : UIImage(systemName: symbol, withConfiguration: configuration)?.withTintColor(foreground, renderingMode: .alwaysOriginal) // MARK: VGram — item 257
    let size = CGSize(width: 30.0, height: 30.0)
    let renderer = UIGraphicsImageRenderer(size: size)
    let image = renderer.image { _ in
        background.setFill()
        UIBezierPath(roundedRect: CGRect(origin: .zero, size: size), cornerRadius: 7.0).fill()
        if let glyph {
            let glyphSize = glyph.size
            glyph.draw(in: CGRect(x: floor((size.width - glyphSize.width) / 2.0), y: floor((size.height - glyphSize.height) / 2.0), width: glyphSize.width, height: glyphSize.height))
        }
    }
    vadoGramIconCache[key] = image
    return image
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
