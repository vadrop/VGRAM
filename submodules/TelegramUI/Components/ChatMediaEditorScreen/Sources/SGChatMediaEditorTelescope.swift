import SGStrings
import PresentationDataUtils
import Foundation
import UIKit
import Display
import LegacyComponents
import MediaEditor
import MediaCropComponent

public func sgChatMediaEditorTelescopeIsVisible(canShow: Bool, isGallery: Bool, isVideo: Bool, isAnimation: Bool, isFilePreview: Bool, policy: ChatMediaEditorTabPolicy = .standard) -> Bool {
    return canShow && !isFilePreview && policy == .standard && chatMediaEditorMuteButtonIsVisible(isGallery: isGallery, isVideo: isVideo, isAnimation: isAnimation)
}

public func sgChatMediaEditorTelescopeChangeConflictsWithPrice(enabling: Bool, hasPaidMedia: Bool) -> Bool {
    return enabling && hasPaidMedia
}

// Telescope is a delivery mode, not a destructive crop edit. Keep the user's
// original crop available when switching back or opening any V2 editing tool.
public func sgChatMediaEditorTelescopePreviewState(values: MediaEditorValues) -> MediaCropState {
    var state = chatMediaEditorCropState(values: values)
    if values.sgSendAsTelescope {
        let side = min(state.cropRect.width, state.cropRect.height)
        state.cropRect = CGRect(x: state.cropRect.midX - side / 2.0, y: state.cropRect.midY - side / 2.0, width: side, height: side)
    }
    return state
}

func sgChatMediaEditorTelescopeButtonFrame(headerFrame: CGRect, safeInsets: UIEdgeInsets, toolbarSide: ChatMediaEditorToolbarSide? = nil) -> CGRect {
    let spacing = toolbarSide == nil ? chatMediaEditorMuteButtonSize / 5.0 : chatMediaEditorMuteButtonLeftInset
    return chatMediaEditorMuteButtonFrame(headerFrame: headerFrame, safeInsets: safeInsets, toolbarSide: toolbarSide).offsetBy(dx: chatMediaEditorMuteButtonSize + spacing, dy: 0.0)
}

extension ChatMediaEditorScreen.Node {
    var sgShowsTelescopePreview: Bool {
        return self.sgIsTelescopeButtonVisible && self.controller?.sgCanSendTelescope == true && !self.mediaEditor.values.videoIsMuted && self.mediaEditor.values.sgSendAsTelescope && (self.activeTool == nil || self.activeTool == .cover)
    }

    var sgIsTelescopeButtonVisible: Bool {
        return sgChatMediaEditorTelescopeIsVisible(canShow: self.controller?.sgCanShowTelescope == true, isGallery: self.isGallery, isVideo: self.subject.isVideo, isAnimation: self.pageModel.currentItem.isAnimation, isFilePreview: self.isFilePreview, policy: self.tabPolicy)
    }

    func sgUpdateTelescopeButton(layout: ContainerViewLayout, safeInsets: UIEdgeInsets, transition: ContainedViewLayoutTransition) {
        self.vgUpdateTelescopeAdjustView()
        guard self.sgIsTelescopeButtonVisible else {
            self.sgTelescopeButton?.removeFromSuperview()
            self.sgTelescopeButton = nil
            return
        }
        let button: UIButton
        if let current = self.sgTelescopeButton {
            button = current
        } else {
            button = UIButton(type: .custom)
            button.backgroundColor = UIColor(white: 0.0, alpha: 0.5)
            button.layer.cornerRadius = chatMediaEditorMuteButtonSize / 2.0
            button.setImage(TGPhotoEditorInterfaceAssets.telescopeIcon(), for: .normal)
            button.setImage(TGPhotoEditorInterfaceAssets.telescopeActiveIcon(), for: .selected)
            button.accessibilityLabel = "Send as Round Video (Telescope)"
            button.addTarget(self, action: #selector(self.sgTelescopeButtonPressed), for: .touchUpInside)
            self.sgTelescopeButton = button
            self.view.insertSubview(button, aboveSubview: self.pagerView)
        }
        button.isSelected = self.mediaEditor.values.sgSendAsTelescope
        button.accessibilityValue = button.isSelected ? "On" : "Off"
        let toolbarMinY = chatMediaEditorBottomPanelFrame(size: layout.size, safeInsets: safeInsets, toolbarHeight: chatMediaEditorToolbarHeight).minY
        let side = self.toolbarSide(layout: layout)
        let headerFrame = chatMediaEditorVideoHeaderFrame(size: layout.size, toolbarMinY: toolbarMinY, captionBaseHeight: self.captionPanelView?.baseHeight() ?? 0.0, safeInsets: safeInsets, toolbarSide: side, reservedCorners: layout.reservedCorners)
        let frame = sgChatMediaEditorTelescopeButtonFrame(headerFrame: headerFrame, safeInsets: safeInsets, toolbarSide: side)
        transition.updateFrame(view: button, frame: frame)
        let hidden = !self.isVideoScrubberShown || self.activeTool != nil || self.isInterfaceHiddenBySwipe || self.isEditingCaption || (layout.inputHeight ?? 0.0) > 0.0 || self.isSending
        transition.updateAlpha(layer: button.layer, alpha: hidden ? 0.0 : 1.0)
        button.isUserInteractionEnabled = !hidden
    }

    @objc func sgTelescopeButtonPressed() {
        guard self.sgIsTelescopeButtonVisible, self.activeTool == nil, !self.isSending, !self.isInvalidated else {
            return
        }
        guard self.controller?.sgCanSendTelescope == true else {
            self.sgPresentTelescopeBotOffer()
            return
        }
        let enabled = !self.mediaEditor.values.sgSendAsTelescope
        if sgChatMediaEditorTelescopeChangeConflictsWithPrice(enabling: enabled, hasPaidMedia: self.controller?.sgHasPaidMedia(self.pageModel.currentItem.uniqueId) == true) {
            self.sgPresentTelescopePaidMediaNotice()
            return
        }
        self.toolStartValues = self.mediaEditor.values
        self.mediaEditor.values = self.mediaEditor.values.withUpdatedSgSendAsTelescope(enabled)
        if enabled {
            self.mediaEditor.setVideoIsMuted(false)
            // MARK: VGRAM — item 244: the whole video stays; past a minute it goes as several round videos
            self.mediaEditor.seek(self.mediaEditor.values.videoTrimRange?.lowerBound ?? 0.0, andPlay: true)
        } else if let saved = self.sgTelescopeSavedCrop {
            // MARK: VGRAM — item 243: the circle's area was only for the round video; the normal crop comes back
            self.mediaEditor.values = self.mediaEditor.values.withUpdatedCrop(rect: saved.cropRect, rotation: saved.cropRotation, orientation: saved.cropOrientation, mirroring: saved.cropMirroring, perspective: saved.cropPerspective)
            self.sgTelescopeSavedCrop = nil
        }
        self.selectionEditCommitted()
        self.requestLayout(transition: .animated(duration: 0.2, curve: .easeInOut))
    }

    func sgPresentTelescopePaidMediaNotice() {
        guard let controller = self.controller else {
            return
        }
        let strings = self.context.sharedContext.currentPresentationData.with { $0 }.strings
        let text = SGLocalizationManager.shared.localizedString("Telescope.PaidMediaConflict", strings.baseLanguageCode)
        controller.present(textAlertController(context: self.context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: strings.Common_OK, action: {})]), in: .window(.root))
    }

    private func sgPresentTelescopeBotOffer() {
        guard let controller = self.controller else {
            return
        }
        let strings = self.context.sharedContext.currentPresentationData.with { $0 }.strings
        let alert = UIAlertController(title: "Convert in @TelescopyBot", message: "by Swiftgram", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: strings.Common_Cancel, style: .cancel))
        alert.addAction(UIAlertAction(title: strings.WebApp_OpenBot, style: .default, handler: { [weak controller] _ in
            guard let url = URL(string: "sg://resolve?domain=TelescopyBot&start=sgconvertdemo") else {
                return
            }
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
            controller?.dismiss()
        }))
        controller.present(alert, animated: true)
    }

    // MARK: VGRAM — item 243: with «Отправить кружком» on, the circle's area is picked right there:
    // drag the video inside the circle to move it, pinch to take a closer or a wider part.
    func vgUpdateTelescopeAdjustView() {
        let shows = self.sgShowsTelescopePreview && !self.isSending && !self.isEditingCaption
        guard shows, self.previewContainerView.window != nil else {
            self.sgTelescopeAdjustView?.removeFromSuperview()
            self.sgTelescopeAdjustView = nil
            return
        }
        let view: UIView
        if let current = self.sgTelescopeAdjustView {
            view = current
        } else {
            view = UIView()
            view.backgroundColor = .clear
            let pan = UIPanGestureRecognizer(target: self, action: #selector(self.vgTelescopePanned(_:)))
            pan.maximumNumberOfTouches = 2
            let pinch = UIPinchGestureRecognizer(target: self, action: #selector(self.vgTelescopePinched(_:)))
            let tap = UITapGestureRecognizer(target: self, action: #selector(self.vgTelescopeTapped))
            for recognizer in [pan, pinch, tap] as [UIGestureRecognizer] {
                recognizer.delegate = VGTelescopeGestureDelegate.shared
                view.addGestureRecognizer(recognizer)
            }
            self.sgTelescopeAdjustView = view
            if let button = self.sgTelescopeButton {
                self.view.insertSubview(view, belowSubview: button)
            } else {
                self.view.insertSubview(view, aboveSubview: self.pagerView)
            }
        }
        let frame = self.previewContainerView.convert(self.previewContainerView.bounds, to: self.view)
        view.frame = frame
        view.layer.cornerRadius = min(frame.width, frame.height) / 2.0
        // MARK: VGram — item 253: a ring around the area, so it looks like a real round video
        view.layer.borderWidth = 3.0
        view.layer.borderColor = UIColor(white: 1.0, alpha: 0.9).cgColor
        view.layer.shadowColor = UIColor.black.cgColor
        view.layer.shadowOpacity = 0.45
        view.layer.shadowRadius = 10.0
        view.layer.shadowOffset = .zero
    }

    @objc func vgTelescopeTapped() {
        guard self.subject.isVideo, self.activeTool == nil, !self.isSending, !self.isInvalidated else {
            return
        }
        self.mediaEditor.togglePlayback()
    }

    @objc func vgTelescopePanned(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            self.vgTelescopeBeginAdjusting()
        case .changed:
            let translation = recognizer.translation(in: recognizer.view)
            recognizer.setTranslation(.zero, in: recognizer.view)
            self.vgTelescopeAdjust(delta: translation, zoom: 1.0)
        case .ended, .cancelled:
            self.vgTelescopeEndAdjusting()
        default:
            break
        }
    }

    @objc func vgTelescopePinched(_ recognizer: UIPinchGestureRecognizer) {
        switch recognizer.state {
        case .began:
            self.vgTelescopeBeginAdjusting()
        case .changed:
            let scale = recognizer.scale
            recognizer.scale = 1.0
            self.vgTelescopeAdjust(delta: .zero, zoom: scale)
        case .ended, .cancelled:
            self.vgTelescopeEndAdjusting()
        default:
            break
        }
    }

    private func vgTelescopeBeginAdjusting() {
        if self.sgTelescopeSavedCrop == nil {
            self.sgTelescopeSavedCrop = self.mediaEditor.values
        }
        self.toolStartValues = self.mediaEditor.values
    }

    private func vgTelescopeEndAdjusting() {
        self.selectionEditCommitted()
        self.requestLayout(transition: .immediate)
    }

    /// Moves the circle's square over the video by a drag in screen points, and makes it smaller or bigger by a pinch.
    private func vgTelescopeAdjust(delta: CGPoint, zoom: CGFloat) {
        guard self.sgShowsTelescopePreview, zoom.isFinite, zoom > 0.0 else {
            return
        }
        let values = self.mediaEditor.values
        let state = sgChatMediaEditorTelescopePreviewState(values: values)
        let size = self.previewContainerView.bounds.size
        let originalSize = state.originalSize
        guard size.width > 0.0, size.height > 0.0, state.cropRect.width > 0.0, originalSize.width > 0.0, originalSize.height > 0.0 else {
            return
        }
        let pointsPerUnit = min(size.width, size.height) / state.cropRect.width
        // The drag happens on screen; the square lives in the video's own coordinates, before turning and mirroring.
        let angle = chatMediaEditorCropPreviewPlacement(state: state, frameSize: size).angle
        let c = cos(-angle)
        let s = sin(-angle)
        var dx = delta.x * c - delta.y * s
        let dy = delta.x * s + delta.y * c
        if state.mirrored {
            dx = -dx
        }
        let maxSide = min(originalSize.width, originalSize.height)
        let side = max(maxSide * 0.2, min(maxSide, state.cropRect.width / zoom))
        var centerX = state.cropRect.midX - dx / pointsPerUnit
        var centerY = state.cropRect.midY - dy / pointsPerUnit
        centerX = max(side / 2.0, min(originalSize.width - side / 2.0, centerX))
        centerY = max(side / 2.0, min(originalSize.height - side / 2.0, centerY))
        let rect = CGRect(x: centerX - side / 2.0, y: centerY - side / 2.0, width: side, height: side)
        self.mediaEditor.values = values.withUpdatedCrop(rect: rect, rotation: values.cropRotation, orientation: values.cropOrientation, mirroring: values.cropMirroring, perspective: values.cropPerspective)
        self.updatePreviewContent(size: size, transition: .immediate)
    }
}

private final class VGTelescopeGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    static let shared = VGTelescopeGestureDelegate()

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        // A drag and a pinch together move and zoom at once
        return gestureRecognizer.view != nil && gestureRecognizer.view === otherGestureRecognizer.view
    }
}
