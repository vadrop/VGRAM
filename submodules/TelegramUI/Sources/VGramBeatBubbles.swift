// MARK: VGRAM — while music plays, the message bubbles on screen pulse with its loudness, each a little
// differently, so the chat moves in time with the song. Off by default; strength in VGRAM → Appearance.
import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import AccountContext
import UniversalMediaPlayer

final class VGBeatBubbles {
    private var disposable: Disposable?
    private weak var historyNode: ChatHistoryListNodeImpl?
    private var smoothed: CGFloat = 0.0
    private var lastApply: Double = 0.0
    private var active = false

    static func enabled() -> Bool {
        // Removed at the user's request (item 183): the dance moved to the profile gifts
        return false
    }

    static func strength() -> CGFloat {
        let value = UserDefaults.standard.double(forKey: "vadogram.beatBubblesStrength")
        return value > 0.0 ? CGFloat(value) : 1.0
    }

    func start(context: AccountContext, historyNode: ChatHistoryListNodeImpl) {
        self.stop()
        guard VGBeatBubbles.enabled() else {
            return
        }
        self.historyNode = historyNode
        let isMusicPlaying = context.sharedContext.mediaManager.globalMediaPlayerState
        |> map { value -> Bool in
            guard let value, value.2 == .music, case let .state(state) = value.1 else {
                return false
            }
            if case .playing = state.status.status {
                return true
            }
            return false
        }
        |> distinctUntilChanged
        self.disposable = (isMusicPlaying
        |> mapToSignal { playing -> Signal<Float?, NoError> in
            if !playing {
                return .single(nil)
            }
            return vgPlaybackLevelPipe.signal() |> map { level -> Float? in return level }
        }
        |> deliverOnMainQueue).start(next: { [weak self] level in
            self?.apply(level: level)
        })
    }

    func stop() {
        self.disposable?.dispose()
        self.disposable = nil
        self.reset()
    }

    private func reset() {
        guard self.active else {
            return
        }
        self.active = false
        self.historyNode?.forEachVisibleItemNode { node in
            node.layer.sublayerTransform = CATransform3DIdentity
        }
    }

    private func apply(level: Float?) {
        guard let level else {
            self.smoothed = 0.0
            self.reset()
            return
        }
        let now = CACurrentMediaTime()
        if now - self.lastApply < 1.0 / 30.0 {
            return
        }
        self.lastApply = now
        let value = CGFloat(max(0.0, min(1.0, level)))
        // Fast attack, slow release: a beat jumps out and settles back
        if value > self.smoothed {
            self.smoothed = self.smoothed * 0.3 + value * 0.7
        } else {
            self.smoothed = self.smoothed * 0.85 + value * 0.15
        }
        self.active = true
        let strength = VGBeatBubbles.strength()
        var index = 0
        self.historyNode?.forEachVisibleItemNode { node in
            let phase = CGFloat(index % 3) * 0.25
            let scale = 1.0 + self.smoothed * 0.05 * strength * (1.0 - phase)
            let shift = (index % 2 == 0 ? 1.0 : -1.0) * self.smoothed * 2.0 * strength
            var transform = CATransform3DMakeScale(scale, scale, 1.0)
            transform = CATransform3DTranslate(transform, shift, 0.0, 0.0)
            node.layer.sublayerTransform = transform
            index += 1
        }
    }
}
