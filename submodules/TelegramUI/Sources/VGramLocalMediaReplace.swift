// MARK: VGram — swap a received photo, video or round video for another one on this device only (like "Edit
// locally" for text). The new file stays in this app's storage; nothing goes to Telegram or the other person,
// and "Restore original" brings the message back as it was.
import Foundation
import UIKit
import AVFoundation
import UniformTypeIdentifiers
import SwiftSignalKit
import TelegramCore
import AccountContext
import LocalMediaResources
import Photos
import PhotosUI
import Display
import SGSettingsUI

enum VGLocalMediaSource {
    case library
    case camera
}

private final class VGLocalMediaPickerDelegate: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    let completion: ([UIImagePickerController.InfoKey: Any]) -> Void

    init(completion: @escaping ([UIImagePickerController.InfoKey: Any]) -> Void) {
        self.completion = completion
    }

    func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
        let completion = self.completion
        picker.dismiss(animated: true, completion: {
            completion(info)
            vgLocalMediaPickerDelegate = nil
        })
    }

    func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        picker.dismiss(animated: true, completion: {
            vgLocalMediaPickerDelegate = nil
        })
    }
}

private var vgLocalMediaPickerDelegate: VGLocalMediaPickerDelegate?

func vgTopViewController() -> UIViewController? {
    let windows = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).flatMap({ $0.windows })
    var top = (windows.first(where: { $0.isKeyWindow }) ?? windows.first)?.rootViewController
    while let presented = top?.presentedViewController {
        top = presented
    }
    return top
}

func vgCanRecordRound() -> Bool {
    return UIImagePickerController.isSourceTypeAvailable(.camera)
}

/// Opens the photo library (or the front camera for a round video) and swaps the message's media for the result.
func vgPresentLocalMediaReplace(context: AccountContext, messageId: EngineMessage.Id, round: Bool, source: VGLocalMediaSource) {
    // MARK: VGRAM — a round from the gallery: pick the video, then move it inside the circle (and pick the part in
    // time) with the same round editor as «Send as round video»
    if round && source == .library {
        vgPresentRoundPicker(context: context, messageId: messageId)
        return
    }
    let picker = UIImagePickerController()
    if source == .camera && UIImagePickerController.isSourceTypeAvailable(.camera) {
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.movie.identifier]
        picker.cameraCaptureMode = .video
        if UIImagePickerController.isCameraDeviceAvailable(.front) {
            picker.cameraDevice = .front
        }
        picker.videoMaximumDuration = 60.0
        picker.videoQuality = .typeHigh
    } else {
        picker.sourceType = .photoLibrary
        picker.mediaTypes = round ? [UTType.movie.identifier] : [UTType.image.identifier, UTType.movie.identifier]
        picker.videoExportPreset = AVAssetExportPresetHighestQuality
    }
    let delegate = VGLocalMediaPickerDelegate(completion: { info in
        if let url = info[.mediaURL] as? URL {
            vgReplaceWithVideo(context: context, messageId: messageId, url: url, round: round)
        } else if let image = (info[.editedImage] as? UIImage) ?? (info[.originalImage] as? UIImage) {
            vgReplaceWithImage(context: context, messageId: messageId, image: image)
        }
    })
    vgLocalMediaPickerDelegate = delegate
    picker.delegate = delegate
    vgTopViewController()?.present(picker, animated: true)
}

private func vgReplaceWithImage(context: AccountContext, messageId: EngineMessage.Id, image: UIImage) {
    let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    // Redraw so the orientation is baked in and the file stays a plain JPEG.
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1.0
    let maxSide: CGFloat = 2560.0
    let scale = min(1.0, maxSide / max(pixelSize.width, pixelSize.height))
    let targetSize = CGSize(width: floor(pixelSize.width * scale), height: floor(pixelSize.height * scale))
    let rendered = UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
        image.draw(in: CGRect(origin: .zero, size: targetSize))
    }
    guard let data = rendered.jpegData(compressionQuality: 0.9) else {
        return
    }
    let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
    context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data)
    let media = TelegramMediaImage(imageId: EngineMedia.Id(namespace: Namespaces.Media.LocalImage, id: Int64.random(in: Int64.min ... Int64.max)), representations: [TelegramMediaImageRepresentation(dimensions: PixelDimensions(targetSize), resource: resource, progressiveSizes: [], immediateThumbnailData: nil, hasVideo: false, isPersonal: false)], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
    let _ = context.engine.messages.vgReplaceMediaLocally(id: messageId, media: media).startStandalone()
}

// MARK: VGRAM — a round video has to be square: the middle square of the picked or recorded video is cut out (the
// rest is cropped, not squeezed), at up to 640×640, before it replaces the round.
private func vgSquareVideo(url: URL, completion: @escaping (URL?) -> Void) {
    vgSquareVideo(asset: AVURLAsset(url: url), crop: nil, timeRange: nil, completion: completion)
}

/// crop: the square to keep, as fractions of the upright picture (nil: the middle square)
private func vgSquareVideo(asset: AVAsset, crop: CGRect?, timeRange: CMTimeRange?, completion: @escaping (URL?) -> Void) {
    guard let track = asset.tracks(withMediaType: .video).first else {
        completion(nil)
        return
    }
    let transform = track.preferredTransform
    let natural = track.naturalSize.applying(transform)
    let oriented = CGSize(width: abs(natural.width), height: abs(natural.height))
    var side = min(oriented.width, oriented.height)
    var origin = CGPoint(x: (oriented.width - side) / 2.0, y: (oriented.height - side) / 2.0)
    if let crop {
        side = max(2.0, min(crop.width * oriented.width, crop.height * oriented.height))
        origin = CGPoint(x: max(0.0, min(oriented.width - side, crop.minX * oriented.width)), y: max(0.0, min(oriented.height - side, crop.minY * oriented.height)))
    }
    if side <= 0.0 {
        completion(nil)
        return
    }
    let outputSide = min(640.0, floor(side / 2.0) * 2.0)
    let scale = outputSide / side
    let composition = AVMutableVideoComposition()
    composition.renderSize = CGSize(width: outputSide, height: outputSide)
    let frameRate = track.nominalFrameRate > 0 ? track.nominalFrameRate : 30.0
    composition.frameDuration = CMTime(value: 1, timescale: CMTimeScale(frameRate.rounded()))
    let instruction = AVMutableVideoCompositionInstruction()
    instruction.timeRange = CMTimeRange(start: .zero, duration: asset.duration)
    let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: track)
    // The track's own rotation first, moved back into positive space, then the centre square scaled to the output.
    let rotated = CGRect(origin: .zero, size: track.naturalSize).applying(transform)
    var t = transform.concatenating(CGAffineTransform(translationX: -rotated.minX, y: -rotated.minY))
    t = t.concatenating(CGAffineTransform(translationX: -origin.x, y: -origin.y))
    t = t.concatenating(CGAffineTransform(scaleX: scale, y: scale))
    layerInstruction.setTransform(t, at: .zero)
    instruction.layerInstructions = [layerInstruction]
    composition.instructions = [instruction]
    guard let export = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
        completion(nil)
        return
    }
    let outputUrl = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("vg-round-\(Int64.random(in: 0 ... Int64.max)).mp4")
    export.outputURL = outputUrl
    export.outputFileType = .mp4
    export.videoComposition = composition
    export.shouldOptimizeForNetworkUse = true
    if let timeRange {
        export.timeRange = timeRange
    }
    export.exportAsynchronously {
        DispatchQueue.main.async {
            completion(export.status == .completed ? outputUrl : nil)
        }
    }
}

private func vgReplaceWithVideo(context: AccountContext, messageId: EngineMessage.Id, url: URL, round: Bool) {
    if round {
        vgSquareVideo(url: url, completion: { squareUrl in
            vgReplaceWithVideoFile(context: context, messageId: messageId, url: squareUrl ?? url, round: true)
        })
    } else {
        vgReplaceWithVideoFile(context: context, messageId: messageId, url: url, round: false)
    }
}

private func vgReplaceWithVideoFile(context: AccountContext, messageId: EngineMessage.Id, url: URL, round: Bool) {
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
        return
    }
    let asset = AVURLAsset(url: url)
    let duration = max(1.0, CMTimeGetSeconds(asset.duration))
    var size = CGSize(width: 640.0, height: 640.0)
    if let track = asset.tracks(withMediaType: .video).first {
        let transformed = track.naturalSize.applying(track.preferredTransform)
        size = CGSize(width: abs(transformed.width), height: abs(transformed.height))
    }
    if round {
        let side = min(size.width, size.height)
        size = CGSize(width: side, height: side)
    }

    var previewRepresentations: [TelegramMediaImageRepresentation] = []
    let generator = AVAssetImageGenerator(asset: asset)
    generator.appliesPreferredTrackTransform = true
    generator.maximumSize = CGSize(width: 480.0, height: 480.0)
    if let cgImage = try? generator.copyCGImage(at: CMTime(seconds: 0.0, preferredTimescale: 600), actualTime: nil), let thumbnailData = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.6) {
        let thumbnailResource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
        context.engine.resources.storeResourceData(id: EngineMediaResource.Id(thumbnailResource.id), data: thumbnailData)
        previewRepresentations.append(TelegramMediaImageRepresentation(dimensions: PixelDimensions(width: Int32(cgImage.width), height: Int32(cgImage.height)), resource: thumbnailResource, progressiveSizes: [], immediateThumbnailData: nil, hasVideo: false, isPersonal: false))
    }

    let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max), size: Int64(data.count))
    context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data)
    let flags: TelegramMediaVideoFlags = round ? [.instantRoundVideo] : [.supportsStreaming]
    let media = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)), partialReference: nil, resource: resource, previewRepresentations: previewRepresentations, videoThumbnails: [], immediateThumbnailData: nil, mimeType: "video/mp4", size: Int64(data.count), attributes: [.FileName(fileName: "video.mp4"), .Video(duration: duration, size: PixelDimensions(size), flags: flags, preloadSize: nil, coverTime: nil, videoCodec: nil)], alternativeRepresentations: [])
    let _ = context.engine.messages.vgReplaceMediaLocally(id: messageId, media: media).startStandalone()
}

private final class VGRoundPickerDelegate: NSObject, PHPickerViewControllerDelegate {
    let completion: (String?) -> Void

    init(completion: @escaping (String?) -> Void) {
        self.completion = completion
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        self.completion(results.first?.assetIdentifier)
    }
}

private var vgRoundPickerDelegate: VGRoundPickerDelegate?

private func vgPresentRoundPicker(context: AccountContext, messageId: EngineMessage.Id) {
    var configuration = PHPickerConfiguration(photoLibrary: .shared())
    configuration.filter = .videos
    configuration.selectionLimit = 1
    let picker = PHPickerViewController(configuration: configuration)
    let delegate = VGRoundPickerDelegate(completion: { identifier in
        vgRoundPickerDelegate = nil
        guard let identifier, let asset = PHAsset.fetchAssets(withLocalIdentifiers: [identifier], options: nil).firstObject else {
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: {
            let editor = ayuGramRoundVideoEditorController(context: context, asset: asset, completion: { selection in
                vgReplaceWithRoundSelection(context: context, messageId: messageId, selection: selection)
            })
            (context.sharedContext.mainWindow?.viewController as? NavigationController)?.pushViewController(editor)
        })
    })
    vgRoundPickerDelegate = delegate
    picker.delegate = delegate
    vgTopViewController()?.present(picker, animated: true)
}

private func vgReplaceWithRoundSelection(context: AccountContext, messageId: EngineMessage.Id, selection: AyuGramRoundVideoSelection) {
    let options = PHVideoRequestOptions()
    options.isNetworkAccessAllowed = true
    options.deliveryMode = .highQualityFormat
    PHImageManager.default().requestAVAsset(forVideo: selection.asset, options: options, resultHandler: { avAsset, _, _ in
        guard let avAsset else {
            return
        }
        let dimensions = selection.dimensions
        let crop = CGRect(x: selection.cropRect.minX / max(1.0, dimensions.width), y: selection.cropRect.minY / max(1.0, dimensions.height), width: selection.cropRect.width / max(1.0, dimensions.width), height: selection.cropRect.height / max(1.0, dimensions.height))
        let timeRange = CMTimeRange(start: CMTime(seconds: selection.start, preferredTimescale: 600), duration: CMTime(seconds: min(60.0, selection.duration), preferredTimescale: 600))
        DispatchQueue.main.async {
            vgSquareVideo(asset: avAsset, crop: crop, timeRange: timeRange, completion: { url in
                if let url {
                    vgReplaceWithVideoFile(context: context, messageId: messageId, url: url, round: true)
                }
            })
        }
    })
}

// MARK: VGRAM — item 294: an album gets several new photos and videos at once, on this device only: the picks
// replace the album's items in order (the first pick the first item, and so on)
private final class VGAlbumPickerDelegate: NSObject, PHPickerViewControllerDelegate {
    let context: AccountContext
    let messageIds: [EngineMessage.Id]

    init(context: AccountContext, messageIds: [EngineMessage.Id]) {
        self.context = context
        self.messageIds = messageIds
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true, completion: nil)
        let context = self.context
        for (index, result) in results.enumerated() where index < self.messageIds.count {
            let messageId = self.messageIds[index]
            let provider = result.itemProvider
            if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
                provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier, completionHandler: { url, _ in
                    guard let url else {
                        return
                    }
                    // The picker's file goes away when this returns: keep a copy
                    let copy = FileManager.default.temporaryDirectory.appendingPathComponent("vg-album-\(Int64.random(in: 1 ... Int64.max)).\(url.pathExtension.isEmpty ? "mov" : url.pathExtension)")
                    guard (try? FileManager.default.copyItem(at: url, to: copy)) != nil else {
                        return
                    }
                    DispatchQueue.main.async {
                        vgReplaceWithVideo(context: context, messageId: messageId, url: copy, round: false)
                    }
                })
            } else if provider.canLoadObject(ofClass: UIImage.self) {
                provider.loadObject(ofClass: UIImage.self, completionHandler: { object, _ in
                    guard let image = object as? UIImage else {
                        return
                    }
                    DispatchQueue.main.async {
                        vgReplaceWithImage(context: context, messageId: messageId, image: image)
                    }
                })
            }
        }
        vgAlbumPickerDelegate = nil
    }
}

private var vgAlbumPickerDelegate: VGAlbumPickerDelegate?

func vgPresentAlbumReplace(context: AccountContext, messageIds: [EngineMessage.Id]) {
    guard !messageIds.isEmpty else {
        return
    }
    var configuration = PHPickerConfiguration()
    configuration.selectionLimit = messageIds.count
    configuration.filter = .any(of: [.images, .videos])
    configuration.selection = .ordered
    let picker = PHPickerViewController(configuration: configuration)
    let delegate = VGAlbumPickerDelegate(context: context, messageIds: messageIds)
    vgAlbumPickerDelegate = delegate
    picker.delegate = delegate
    vgTopViewController()?.present(picker, animated: true)
}
