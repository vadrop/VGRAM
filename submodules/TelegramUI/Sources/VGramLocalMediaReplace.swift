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
import SaveToCameraRoll
import UndoUI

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
    if !round {
        vgPresentAlbumReplace(context: context, messageIds: [messageId], selectedId: messageId, ru: vgTelegramLanguageRu())
        return
    }
    if source == .library {
        vgPresentRoundPicker(context: context, messageId: messageId)
        return
    }
    guard vgCanRecordRound() else { return }
    let picker = UIImagePickerController()
    picker.sourceType = .camera
    picker.mediaTypes = [UTType.movie.identifier]
    picker.cameraCaptureMode = .video
    if UIImagePickerController.isCameraDeviceAvailable(.front) {
        picker.cameraDevice = .front
    }
    picker.videoMaximumDuration = 60.0
    picker.videoQuality = .typeHigh
    let delegate = VGLocalMediaPickerDelegate(completion: { info in
        if let url = info[.mediaURL] as? URL {
            vgSquareVideo(url: url, completion: { squareUrl in
                vgReplaceWithRoundFile(context: context, messageId: messageId, url: squareUrl ?? url)
            })
        }
    })
    vgLocalMediaPickerDelegate = delegate
    picker.delegate = delegate
    vgTopViewController()?.present(picker, animated: true)
}

private func vgLocalPhoto(context: AccountContext, image: UIImage) -> TelegramMediaImage? {
    let pixelSize = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
    // Redraw so the orientation is baked in and the file stays a plain JPEG.
    let format = UIGraphicsImageRendererFormat()
    format.scale = 1.0
    let maxSide: CGFloat = 2560.0
    let scale = min(1.0, maxSide / max(pixelSize.width, pixelSize.height))
    let targetSize = CGSize(width: max(1, floor(pixelSize.width * scale)), height: max(1, floor(pixelSize.height * scale)))
    let rendered = UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
        image.draw(in: CGRect(origin: .zero, size: targetSize))
    }
    guard let data = rendered.jpegData(compressionQuality: 0.9) else {
        return nil
    }
    let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
    context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data)
    let media = TelegramMediaImage(imageId: EngineMedia.Id(namespace: Namespaces.Media.LocalImage, id: Int64.random(in: Int64.min ... Int64.max)), representations: [TelegramMediaImageRepresentation(dimensions: PixelDimensions(targetSize), resource: resource, progressiveSizes: [], immediateThumbnailData: nil, hasVideo: false, isPersonal: false)], immediateThumbnailData: nil, reference: nil, partialReference: nil, flags: [])
    return media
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

private func vgReplaceWithRoundFile(context: AccountContext, messageId: EngineMessage.Id, url: URL) {
    guard let media = vgLocalVideo(context: context, url: url, round: true) else { return }
    let _ = context.engine.messages.vgReplaceMediaLocally(id: messageId, media: media).startStandalone()
}

private func vgLocalVideo(context: AccountContext, url: URL, round: Bool) -> TelegramMediaFile? {
    let asset = AVURLAsset(url: url)
    let duration = CMTimeGetSeconds(asset.duration)
    guard duration.isFinite, duration > 0, let track = asset.tracks(withMediaType: .video).first,
          let data = try? Data(contentsOf: url, options: .mappedIfSafe), !data.isEmpty else { return nil }
    let transformed = track.naturalSize.applying(track.preferredTransform)
    var size = CGSize(width: abs(transformed.width), height: abs(transformed.height))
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
    let isQuickTime = url.pathExtension.lowercased() == "mov"
    let media = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)), partialReference: nil, resource: resource, previewRepresentations: previewRepresentations, videoThumbnails: [], immediateThumbnailData: nil, mimeType: isQuickTime ? "video/quicktime" : "video/mp4", size: Int64(data.count), attributes: [.FileName(fileName: isQuickTime ? "video.mov" : "video.mp4"), .Video(duration: duration, size: PixelDimensions(size), flags: flags, preloadSize: nil, coverTime: nil, videoCodec: nil)], alternativeRepresentations: [])
    return media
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
                    vgReplaceWithRoundFile(context: context, messageId: messageId, url: url)
                }
            })
        }
    })
}

private func vgLocalFeedback(_ context: AccountContext, _ text: String) {
    DispatchQueue.main.async {
        let presentation = context.sharedContext.currentPresentationData.with { $0 }
        let overlay = UndoOverlayController(presentationData: presentation, content: .info(title: nil, text: text, timeout: 3, customUndoText: nil), elevatedLayout: false, action: { _ in true })
        context.sharedContext.presentGlobalController(overlay, nil)
    }
}

// The regular save signal also completes on denied access. Confirm the actual Photos write
// before reporting success. Fetch only in response to the explicit long-press menu action.
func vgSaveRoundToPhotos(context: AccountContext, reference: AnyMediaReference, peerId: EnginePeer.Id, ru: Bool) {
    let failure = ru ? "Не удалось сохранить кружок. Проверь доступ к фото и наличие видео." : "Could not save the video message. Check Photos access and video availability."
    let path: Signal<String?, NoError> = fetchMediaData(context: context, userLocation: .peer(peerId), mediaReference: reference)
    |> map { state, _ -> String? in
        if case let .data(data) = state, data.isComplete { return data.path }
        return nil
    }
    |> filter { $0 != nil }
    |> take(1)
    |> timeout(90.0, queue: Queue.concurrentDefaultQueue(), alternate: .single(nil))
    |> deliverOnMainQueue
    var received = false
    let _ = path.startStandalone(next: { source in
        guard let source else { return }
        received = true
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp4")
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try FileManager.default.copyItem(at: URL(fileURLWithPath: source), to: copy)
            } catch {
                vgLocalFeedback(context, failure)
                return
            }
            DispatchQueue.main.async {
                PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
                    guard status == .authorized || status == .limited else {
                        try? FileManager.default.removeItem(at: copy)
                        vgLocalFeedback(context, failure)
                        return
                    }
                    PHPhotoLibrary.shared().performChanges({
                        PHAssetCreationRequest.forAsset().addResource(with: .video, fileURL: copy, options: nil)
                    }, completionHandler: { success, _ in
                        try? FileManager.default.removeItem(at: copy)
                        vgLocalFeedback(context, success ? (ru ? "Кружок сохранён в «Фото»" : "Video message saved to Photos") : failure)
                    })
                }
            }
        }
    }, completed: {
        if !received { vgLocalFeedback(context, failure) }
    })
}

private final class VGLocalDateController: UIViewController {
    let picker = UIDatePicker()
    var apply: ((Int32) -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(cancel))
        navigationItem.rightBarButtonItem = UIBarButtonItem(barButtonSystemItem: .done, target: self, action: #selector(done))
        picker.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(picker)
        let guide = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            picker.centerXAnchor.constraint(equalTo: guide.centerXAnchor),
            picker.centerYAnchor.constraint(equalTo: guide.centerYAnchor),
            picker.widthAnchor.constraint(lessThanOrEqualTo: guide.widthAnchor),
            picker.heightAnchor.constraint(lessThanOrEqualTo: guide.heightAnchor)
        ])
    }

    @objc private func cancel() { dismiss(animated: true) }

    @objc private func done() {
        let timestamp = Int32(clamping: Int64(picker.date.timeIntervalSince1970))
        let apply = self.apply
        dismiss(animated: true) { apply?(timestamp) }
    }
}

func vgPresentLocalDatePicker(context: AccountContext, ids: [EngineMessage.Id], timestamp: Int32, ru: Bool) {
    let controller = VGLocalDateController()
    controller.title = ru ? "Дата и время отправки" : "Sent date and time"
    controller.picker.datePickerMode = .dateAndTime
    controller.picker.preferredDatePickerStyle = .inline
    controller.picker.locale = ru ? Locale(identifier: "ru_RU") : .current
    controller.picker.minimumDate = Date(timeIntervalSince1970: 1)
    controller.picker.maximumDate = Date()
    controller.picker.date = Date(timeIntervalSince1970: TimeInterval(timestamp))
    controller.apply = { value in
        let _ = context.engine.messages.vgChangeLocalDate(ids: ids, timestamp: value).startStandalone(next: { changed in
            if !changed { vgLocalFeedback(context, ru ? "Сообщение больше недоступно" : "Message no longer available") }
        })
    }
    let navigation = UINavigationController(rootViewController: controller)
    navigation.modalPresentationStyle = .pageSheet
    vgTopViewController()?.present(navigation, animated: true)
}

// Decode one item at a time. A provider URL is valid only until its callback returns.
// Don't change history until every item (including any iCloud download) is ready.
private final class VGAlbumPickerDelegate: NSObject, PHPickerViewControllerDelegate {
    let context: AccountContext
    let messageIds: [EngineMessage.Id]
    let selectedId: EngineMessage.Id
    let ru: Bool

    init(context: AccountContext, messageIds: [EngineMessage.Id], selectedId: EngineMessage.Id, ru: Bool) {
        self.context = context
        self.messageIds = messageIds
        self.selectedId = selectedId
        self.ru = ru
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        vgAlbumPickerDelegate = nil
        guard !results.isEmpty else { return }
        self.load(results, ready: [])
    }

    private func load(_ results: [PHPickerResult], ready: [EngineRawMedia]) {
        if ready.count == results.count {
            let ids = ready.count == 1 ? [selectedId] : messageIds
            let _ = context.engine.messages.vgReplaceLocalAlbum(ids: ids, media: ready).startStandalone(next: { [self] changed in
                if !changed { self.failed() }
            })
            return
        }
        let provider = results[ready.count].itemProvider
        let accept: (EngineRawMedia?) -> Void = { [self] media in
            guard let media else {
                self.failed()
                return
            }
            DispatchQueue.main.async { self.load(results, ready: ready + [media]) }
        }
        if provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier) {
            provider.loadFileRepresentation(forTypeIdentifier: UTType.movie.identifier) { [self] url, _ in
                guard let url else { accept(nil); return }
                accept(vgLocalVideo(context: self.context, url: url, round: false))
            }
        } else if provider.canLoadObject(ofClass: UIImage.self) {
            provider.loadObject(ofClass: UIImage.self) { [self] object, _ in
                guard let image = object as? UIImage else { accept(nil); return }
                accept(vgLocalPhoto(context: self.context, image: image))
            }
        } else {
            accept(nil)
        }
    }

    private func failed() {
        vgLocalFeedback(context, ru ? "Не удалось заменить вложения. Сообщение не изменено." : "Could not replace attachments. The message was left unchanged.")
    }
}

private var vgAlbumPickerDelegate: VGAlbumPickerDelegate?

func vgPresentAlbumReplace(context: AccountContext, messageIds: [EngineMessage.Id], selectedId: EngineMessage.Id, ru: Bool) {
    guard let host = vgTopViewController(), !messageIds.isEmpty else { return }
    var configuration = PHPickerConfiguration()
    configuration.selectionLimit = messageIds.count == 1 ? 10 : min(10, messageIds.count)
    configuration.filter = .any(of: [.images, .videos])
    configuration.selection = .ordered
    let picker = PHPickerViewController(configuration: configuration)
    let delegate = VGAlbumPickerDelegate(context: context, messageIds: messageIds, selectedId: selectedId, ru: ru)
    vgAlbumPickerDelegate = delegate
    picker.delegate = delegate
    host.present(picker, animated: true)
}
