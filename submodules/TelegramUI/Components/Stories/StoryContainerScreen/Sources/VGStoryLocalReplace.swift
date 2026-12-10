import Foundation
import UIKit
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers
import TelegramCore

// MARK: VGRAM — item 315: someone's story can be shown with your own photo or video, on this phone only.
// The story itself is not touched: the viewer draws the chosen file over it. "Вернуть историю" removes the file.

let vgStoryReplacementChanged = Notification.Name("VGRAMStoryReplacementChanged")

private func vgStoryReplacementDirectory() -> URL {
    let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
    let url = base.appendingPathComponent("vgram-story-replace", isDirectory: true)
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func vgStoryReplacementBase(peerId: EnginePeer.Id, storyId: Int32) -> URL {
    return vgStoryReplacementDirectory().appendingPathComponent("\(peerId.toInt64())_\(storyId)")
}

/// The local file shown instead of the story, if one was chosen.
func vgStoryReplacement(peerId: EnginePeer.Id, storyId: Int32) -> (url: URL, isVideo: Bool)? {
    let base = vgStoryReplacementBase(peerId: peerId, storyId: storyId)
    let image = base.appendingPathExtension("jpg")
    if FileManager.default.fileExists(atPath: image.path) {
        return (image, false)
    }
    let video = base.appendingPathExtension("mov")
    if FileManager.default.fileExists(atPath: video.path) {
        return (video, true)
    }
    return nil
}

func vgRemoveStoryReplacement(peerId: EnginePeer.Id, storyId: Int32) {
    let base = vgStoryReplacementBase(peerId: peerId, storyId: storyId)
    try? FileManager.default.removeItem(at: base.appendingPathExtension("jpg"))
    try? FileManager.default.removeItem(at: base.appendingPathExtension("mov"))
    NotificationCenter.default.post(name: vgStoryReplacementChanged, object: nil)
}

private var vgStoryPickerDelegate: VGStoryPickerDelegate?

private final class VGStoryPickerDelegate: NSObject, PHPickerViewControllerDelegate {
    let peerId: EnginePeer.Id
    let storyId: Int32
    let finished: () -> Void

    init(peerId: EnginePeer.Id, storyId: Int32, finished: @escaping () -> Void) {
        self.peerId = peerId
        self.storyId = storyId
        self.finished = finished
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true, completion: nil)
        let finished = self.finished
        let base = vgStoryReplacementBase(peerId: self.peerId, storyId: self.storyId)
        let done: () -> Void = {
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: vgStoryReplacementChanged, object: nil)
                finished()
            }
        }
        if let provider = results.first?.itemProvider {
            if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier, completionHandler: { url, _ in
                    if let url {
                        try? FileManager.default.removeItem(at: base.appendingPathExtension("jpg"))
                        try? FileManager.default.removeItem(at: base.appendingPathExtension("mov"))
                        try? FileManager.default.copyItem(at: url, to: base.appendingPathExtension("mov"))
                    }
                    done()
                })
            } else if provider.canLoadObject(ofClass: UIImage.self) {
                provider.loadObject(ofClass: UIImage.self, completionHandler: { object, _ in
                    if let image = object as? UIImage, let data = image.jpegData(compressionQuality: 0.9) {
                        try? FileManager.default.removeItem(at: base.appendingPathExtension("mov"))
                        try? data.write(to: base.appendingPathExtension("jpg"), options: .atomic)
                    }
                    done()
                })
            } else {
                done()
            }
        } else {
            DispatchQueue.main.async {
                finished()
            }
        }
        vgStoryPickerDelegate = nil
    }
}

/// Opens the photo library; the chosen photo or video is shown instead of this story from now on.
func vgPresentStoryReplacePicker(from controller: UIViewController, peerId: EnginePeer.Id, storyId: Int32, finished: @escaping () -> Void) {
    var configuration = PHPickerConfiguration()
    configuration.selectionLimit = 1
    configuration.filter = .any(of: [.images, .videos])
    let picker = PHPickerViewController(configuration: configuration)
    let delegate = VGStoryPickerDelegate(peerId: peerId, storyId: storyId, finished: finished)
    vgStoryPickerDelegate = delegate
    picker.delegate = delegate
    controller.present(picker, animated: true, completion: nil)
}

/// Drawn over the story's own picture while a replacement is set.
final class VGStoryReplacementView: UIView {
    private let imageView = UIImageView()
    private var player: AVQueuePlayer?
    private var looper: AVPlayerLooper?
    private var playerLayer: AVPlayerLayer?
    private var currentURL: URL?

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.backgroundColor = .black
        self.clipsToBounds = true
        self.isUserInteractionEnabled = false
        self.imageView.contentMode = .scaleAspectFill
        self.addSubview(self.imageView)
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    func update(url: URL, isVideo: Bool, playing: Bool) {
        if self.currentURL != url {
            self.currentURL = url
            self.player?.pause()
            self.playerLayer?.removeFromSuperlayer()
            self.player = nil
            self.looper = nil
            self.playerLayer = nil
            self.imageView.image = nil
            if isVideo {
                let player = AVQueuePlayer()
                player.isMuted = false
                self.looper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: url))
                let layer = AVPlayerLayer(player: player)
                layer.videoGravity = .resizeAspectFill
                self.layer.addSublayer(layer)
                self.player = player
                self.playerLayer = layer
            } else {
                self.imageView.image = UIImage(contentsOfFile: url.path)
            }
        }
        if let player = self.player {
            if playing {
                player.play()
            } else {
                player.pause()
            }
        }
        self.setNeedsLayout()
    }

    func stop() {
        self.player?.pause()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.imageView.frame = self.bounds
        self.playerLayer?.frame = self.bounds
    }
}
