// MARK: VadoGram — black-and-white look for every mod screen: switches, accents and row icons.
import Foundation
import UIKit
import Display
import TelegramPresentationData

private var vadoGramMonochromeCache: (source: PresentationTheme, result: PresentationTheme)?

/// The same presentation data with a monochrome accent: black on light themes, white on dark ones.
public func vadoGramMonochrome(_ presentationData: PresentationData) -> PresentationData {
    let theme = presentationData.theme
    if let cache = vadoGramMonochromeCache, cache.source === theme {
        return presentationData.withUpdated(theme: cache.result)
    }
    let dark = theme.overallDarkAppearance
    let mono: UIColor = dark ? .white : .black
    let switchColors = theme.list.itemSwitchColors.withUpdated(handleColor: dark ? .black : .white, positiveColor: mono)
    let list = theme.list.withUpdated(itemAccentColor: mono, itemSwitchColors: switchColors)
    let navigationBar = theme.rootController.navigationBar.withUpdated(buttonColor: mono, accentTextColor: mono)
    let rootController = theme.rootController.withUpdated(navigationBar: navigationBar)
    let result = PresentationTheme(name: theme.name, index: theme.index, referenceTheme: theme.referenceTheme, overallDarkAppearance: theme.overallDarkAppearance, intro: theme.intro, passcode: theme.passcode, rootController: rootController, list: list, chatList: theme.chatList, chat: theme.chat, actionSheet: theme.actionSheet, contextMenu: theme.contextMenu, inAppNotification: theme.inAppNotification, chart: theme.chart, preview: theme.preview)
    vadoGramMonochromeCache = (theme, result)
    return presentationData.withUpdated(theme: result)
}

private var vadoGramIconCache: [String: UIImage] = [:]

/// A 30 pt settings icon: an SF Symbol on a rounded square, black and white (inverted on dark themes).
public func vadoGramIcon(_ symbol: String, dark: Bool) -> UIImage? {
    let key = symbol + (dark ? "|d" : "|l")
    if let image = vadoGramIconCache[key] {
        return image
    }
    let background: UIColor = dark ? .white : .black
    let foreground: UIColor = dark ? .black : .white
    let configuration = UIImage.SymbolConfiguration(pointSize: 15.0, weight: .semibold)
    let glyph = UIImage(systemName: symbol, withConfiguration: configuration)?.withTintColor(foreground, renderingMode: .alwaysOriginal)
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
