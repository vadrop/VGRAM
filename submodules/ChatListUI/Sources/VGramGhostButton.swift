// MARK: VGram — ghost-mode button in the chat list header. Icon from AyuGram iOS by mapix (GPL-2.0).
import Foundation
import UIKit
import Display
import SwiftSignalKit
import SGSimpleSettings
import TelegramCore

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

/// Ghost mode is on when every part of it is on (read receipts, typing, online, stories).
func vgGhostModeEnabled() -> Bool {
    let settings = SGSimpleSettings.shared
    return settings.ghostReadReceipts && settings.ghostTyping && settings.ghostOnlineStatus && settings.storyStealthMode
}

func vgSetGhostMode(_ enabled: Bool) {
    let settings = SGSimpleSettings.shared
    settings.ghostReadReceipts = enabled
    settings.ghostTyping = enabled
    settings.ghostOnlineStatus = enabled
    settings.storyStealthMode = enabled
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
        let activityObserver = NotificationCenter.default.addObserver(forName: vgActivityLogChangedNotification, object: nil, queue: .main, using: { _ in
            subscriber.putNext(0)
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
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
