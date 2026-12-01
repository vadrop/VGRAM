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

private func vgTopViewController() -> UIViewController? {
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

private func vgReplaceWithVideo(context: AccountContext, messageId: EngineMessage.Id, url: URL, round: Bool) {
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
