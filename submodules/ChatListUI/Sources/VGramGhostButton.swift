// MARK: VGram — ghost-mode button in the chat list header. Icon from AyuGram iOS by mapix (GPL-2.0).
import Foundation
import UIKit
import Display
import SwiftSignalKit
import SGSimpleSettings
import TelegramCore
import TelegramPresentationData
import SGStrings

private func ayuGhostPath() -> UIBezierPath {
    let path = UIBezierPath()
    path.move(to: CGPoint(x: 8.4, y: 21.0))
    path.addLine(to: CGPoint(x: 8.4, y: 13.4))
    path.addArc(withCenter: CGPoint(x: 15.0, y: 13.4), radius: 6.6, startAngle: .pi, endAngle: 0.0, clockwise: true)
    path.addLine(to: CGPoint(x: 21.6, y: 21.0))
    for x in [19.4, 15.0, 10.6] as [CGFloat] {
        path.addArc(withCenter: CGPoint(x: x, y: 21.0), radius: 2.2, startAngle: 0.0, endAngle: .pi, clockwise: true)
    }
    path.close()
    path.lineJoinStyle = .round
    path.lineCapStyle = .round
    return path
}

private func ayuGhostEyes() -> [CGRect] {
    return [
        CGRect(x: 11.8, y: 12.2, width: 2.4, height: 3.6),
        CGRect(x: 16.2, y: 12.2, width: 2.4, height: 3.6)
    ]
}

private let ayuGhostIconOff: UIImage? = {
    let image = generateImage(CGSize(width: 30.0, height: 30.0), rotatedContext: { size, context in
        context.clear(CGRect(origin: .zero, size: size))
        context.setStrokeColor(UIColor.black.cgColor)
        context.setFillColor(UIColor.black.cgColor)
        context.setLineWidth(1.66)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.addPath(ayuGhostPath().cgPath)
        context.strokePath()
        for eye in ayuGhostEyes() {
            context.fillEllipse(in: eye)
        }
    })
    return image?.withRenderingMode(.alwaysTemplate)
}()

private let ayuGhostIconOn: UIImage? = {
    let image = generateImage(CGSize(width: 30.0, height: 30.0), rotatedContext: { size, context in
        context.clear(CGRect(origin: .zero, size: size))
        context.setStrokeColor(UIColor.black.cgColor)
        context.setFillColor(UIColor.black.cgColor)
        context.setLineWidth(1.66)
        context.setLineJoin(.round)
        context.setLineCap(.round)
        context.addPath(ayuGhostPath().cgPath)
        context.drawPath(using: .fillStroke)
        context.setBlendMode(.clear)
        for eye in ayuGhostEyes() {
            context.fillEllipse(in: eye)
        }
    })
    return image?.withRenderingMode(.alwaysTemplate)
}()

func ayuGramGhostButtonIcon(enabled: Bool) -> UIImage {
    return (enabled ? ayuGhostIconOn : ayuGhostIconOff) ?? UIImage()
}

/// With a schedule, reflect the selected active profile; otherwise keep the original master behavior.
func vgGhostModeEnabled() -> Bool {
    let settings = SGSimpleSettings.shared
    return settings.isGhostModeActive
}

func vgSetGhostMode(_ enabled: Bool) {
    let settings = SGSimpleSettings.shared
    settings.setGhostMode(enabled)
    NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
}

/// Fires once at start and again whenever a VGram setting changes, so the header redraws the button.
func vgSettingsChangedSignal() -> Signal<Int, NoError> {
    return Signal { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: AyuGramSettings.didChange, object: nil, queue: .main, using: { _ in
            subscriber.putNext(0)
        })
        // MARK: VGram — redraw the deleted-and-edited dot when something new is logged or the list is opened
        var previous = vgGhostModeEnabled()
        let tick = SwiftSignalKit.Timer(timeout: 10, repeat: true, completion: {
            let value = vgGhostModeEnabled()
            if previous != value {
                previous = value
                subscriber.putNext(0)
            }
        }, queue: .mainQueue())
        tick.start()
        let activityObserver = NotificationCenter.default.addObserver(forName: vgActivityLogChangedNotification, object: nil, queue: .main, using: { _ in
            subscriber.putNext(0)
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
            tick.invalidate()
            NotificationCenter.default.removeObserver(activityObserver)
        }
    }
}

// MARK: VGram — the deleted-and-edited button: a clock with an arrow, and a dot while there is something new
private var vgActivityIconCache: [Bool: UIImage] = [:]

func vgActivityButtonIcon(hasNew: Bool) -> UIImage {
    if let image = vgActivityIconCache[hasNew] {
        return image
    }
    let size = CGSize(width: 30.0, height: 30.0)
    let configuration = UIImage.SymbolConfiguration(pointSize: 17.0, weight: .regular)
    let glyph = UIImage(systemName: "clock.arrow.circlepath", withConfiguration: configuration)
    let image = UIGraphicsImageRenderer(size: size).image { context in
        if let glyph {
            let glyphSize = glyph.size
            glyph.withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: CGRect(x: floor((size.width - glyphSize.width) / 2.0), y: floor((size.height - glyphSize.height) / 2.0), width: glyphSize.width, height: glyphSize.height))
        }
        if hasNew {
            let dot = CGRect(x: size.width - 10.0, y: 3.0, width: 8.0, height: 8.0)
            context.cgContext.setBlendMode(.clear)
            context.cgContext.fillEllipse(in: dot.insetBy(dx: -1.5, dy: -1.5))
            context.cgContext.setBlendMode(.normal)
            UIColor.black.setFill()
            context.cgContext.fillEllipse(in: dot)
        }
    }.withRenderingMode(.alwaysTemplate)
    vgActivityIconCache[hasNew] = image
    return image
}

// MARK: VGram — holding the ghost button opens the ghost settings right here, no trip to Settings
private func vgGhostChanged() {
    SGSimpleSettings.shared.synchronizeShared()
    NotificationCenter.default.post(name: AyuGramSettings.didChange, object: nil)
}

func vgPresentGhostQuickSettings(presentationData: PresentationData, present: @escaping (ViewController) -> Void, openAll: (() -> Void)? = nil) {
    let lang = presentationData.strings.baseLanguageCode
    let settings = SGSimpleSettings.shared
    let actionSheet = ActionSheetController(presentationData: presentationData)
    actionSheet.setItemGroups([
        ActionSheetItemGroup(items: [
            ActionSheetTextItem(title: settings.ghostSchedule.enabled ? (lang.hasPrefix("ru") ? "Расписание управляет невидимкой автоматически. Статус, набор текста и просмотры историй здесь — сохранённые ручные настройки." : "The schedule controls Ghost Mode automatically. Online status, typing and story views here are the saved manual settings.") : i18n("VGram.GhostQuick.Title", lang)),
            ActionSheetSwitchItem(title: i18n("Settings.Mod.Ghost.OnlineStatus", lang), isOn: settings.isGhostManuallyEnabled(.online), action: { value in
                SGSimpleSettings.shared.ghostOnlineStatus = value
                vgGhostChanged()
            }),
            ActionSheetSwitchItem(title: i18n("Settings.Mod.Ghost.Typing", lang), isOn: settings.isGhostManuallyEnabled(.typing), action: { value in
                SGSimpleSettings.shared.ghostTyping = value
                vgGhostChanged()
            }),
            ActionSheetSwitchItem(title: i18n("VGram.GhostHideRecording", lang), isOn: VadoGramSettings.ghostHideRecording, action: { value in
                VadoGramSettings.ghostHideRecording = value
                vgGhostChanged()
            }),
            ActionSheetSwitchItem(title: i18n("VGram.GhostHideUploading", lang), isOn: VadoGramSettings.ghostHideUploading, action: { value in
                VadoGramSettings.ghostHideUploading = value
                vgGhostChanged()
            }),
            ActionSheetSwitchItem(title: i18n("VGram.GhostHideListened", lang), isOn: VadoGramSettings.ghostHideListened, action: { value in
                VadoGramSettings.ghostHideListened = value
                vgGhostChanged()
            }),
            ActionSheetSwitchItem(title: lang.hasPrefix("ru") ? "Скрывать просмотр историй" : "Hide story views", isOn: settings.isGhostManuallyEnabled(.stories), action: { value in
                SGSimpleSettings.shared.storyStealthMode = value
                vgGhostChanged()
            })
        ]),
        ActionSheetItemGroup(items: [
            ActionSheetSwitchItem(title: i18n("VGram.OfflineAfterSending", lang), isOn: VadoGramSettings.offlineAfterSending, action: { value in
                VadoGramSettings.offlineAfterSending = value
                vgGhostChanged()
            }),
            ActionSheetSwitchItem(title: i18n("VGram.GhostQuick.Scheduled", lang), isOn: VadoGramSettings.ghostSendDelay, action: { value in
                VadoGramSettings.ghostSendDelay = value
                vgGhostChanged()
            }),
            ActionSheetSwitchItem(title: i18n("VGram.GhostSilentSend", lang), isOn: VadoGramSettings.ghostSilentSend, action: { value in
                VadoGramSettings.ghostSilentSend = value
                vgGhostChanged()
            }),
            ActionSheetSwitchItem(title: i18n("VGram.ReadOnSend", lang), isOn: VadoGramSettings.readOnSend, action: { value in
                VadoGramSettings.readOnSend = value
                vgGhostChanged()
            }),
            ActionSheetSwitchItem(title: i18n("VGram.ReadOnReaction", lang), isOn: VadoGramSettings.readOnReaction, action: { value in
                VadoGramSettings.readOnReaction = value
                vgGhostChanged()
            })
        ]),
        ActionSheetItemGroup(items: [
            // MARK: VGRAM — item 282: the rest (exceptions, item by item) in VGRAM → Ghost mode
            ActionSheetButtonItem(title: lang.hasPrefix("ru") ? "Все настройки и исключения" : "All settings and exceptions", action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                openAll?()
            }),
            ActionSheetButtonItem(title: presentationData.strings.Common_Done, font: .bold, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
            })
        ])
    ])
    present(actionSheet)
}

// MARK: VGram — the assistant button: SF "sparkles"
private var vgAssistantIconCache: UIImage?

func vgAssistantButtonIcon() -> UIImage {
    if let image = vgAssistantIconCache {
        return image
    }
    let configuration = UIImage.SymbolConfiguration(pointSize: 19.0, weight: .regular)
    let image = (UIImage(systemName: "sparkles", withConfiguration: configuration) ?? UIImage()).withRenderingMode(.alwaysTemplate)
    vgAssistantIconCache = image
    return image
}

// MARK: VGRAM — the notes button in the chat list header
private var vgNotesIconCache: UIImage?

func vgNotesButtonIcon() -> UIImage {
    if let image = vgNotesIconCache {
        return image
    }
    let size = CGSize(width: 30.0, height: 30.0)
    let configuration = UIImage.SymbolConfiguration(pointSize: 17.0, weight: .regular)
    let glyph = UIImage(systemName: "note.text", withConfiguration: configuration)
    let image = UIGraphicsImageRenderer(size: size).image { _ in
        if let glyph {
            let glyphSize = glyph.size
            glyph.withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: CGRect(x: floor((size.width - glyphSize.width) / 2.0), y: floor((size.height - glyphSize.height) / 2.0), width: glyphSize.width, height: glyphSize.height))
        }
    }.withRenderingMode(.alwaysTemplate)
    vgNotesIconCache = image
    return image
}

// MARK: VGRAM — the feed button in the chat list header
private var vgFeedIconCache: UIImage?

func vgFeedButtonIcon() -> UIImage {
    if let image = vgFeedIconCache {
        return image
    }
    let size = CGSize(width: 30.0, height: 30.0)
    let configuration = UIImage.SymbolConfiguration(pointSize: 17.0, weight: .regular)
    let glyph = UIImage(systemName: "newspaper", withConfiguration: configuration)
    let image = UIGraphicsImageRenderer(size: size).image { _ in
        if let glyph {
            let glyphSize = glyph.size
            glyph.withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: CGRect(x: floor((size.width - glyphSize.width) / 2.0), y: floor((size.height - glyphSize.height) / 2.0), width: glyphSize.width, height: glyphSize.height))
        }
    }.withRenderingMode(.alwaysTemplate)
    vgFeedIconCache = image
    return image
}

// MARK: VGRAM — the bookmarks button in the chat list header
private var vgBookmarksIconCache: UIImage?

func vgBookmarksButtonIcon() -> UIImage {
    if let image = vgBookmarksIconCache {
        return image
    }
    let size = CGSize(width: 30.0, height: 30.0)
    let configuration = UIImage.SymbolConfiguration(pointSize: 17.0, weight: .regular)
    let glyph = UIImage(systemName: "bookmark", withConfiguration: configuration)
    let image = UIGraphicsImageRenderer(size: size).image { _ in
        if let glyph {
            let glyphSize = glyph.size
            glyph.withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: CGRect(x: floor((size.width - glyphSize.width) / 2.0), y: floor((size.height - glyphSize.height) / 2.0), width: glyphSize.width, height: glyphSize.height))
        }
    }.withRenderingMode(.alwaysTemplate)
    vgBookmarksIconCache = image
    return image
}

// MARK: VGRAM — a header button drawn from an SF Symbol
private var vgSymbolIconCache: [String: UIImage] = [:]

func vgSymbolButtonIcon(_ name: String) -> UIImage {
    if let image = vgSymbolIconCache[name] {
        return image
    }
    let size = CGSize(width: 30.0, height: 30.0)
    let configuration = UIImage.SymbolConfiguration(pointSize: 17.0, weight: .regular)
    let glyph = UIImage(systemName: name, withConfiguration: configuration)
    let image = UIGraphicsImageRenderer(size: size).image { _ in
        if let glyph {
            let glyphSize = glyph.size
            glyph.withTintColor(.black, renderingMode: .alwaysOriginal).draw(in: CGRect(x: floor((size.width - glyphSize.width) / 2.0), y: floor((size.height - glyphSize.height) / 2.0), width: glyphSize.width, height: glyphSize.height))
        }
    }.withRenderingMode(.alwaysTemplate)
    vgSymbolIconCache[name] = image
    return image
}
