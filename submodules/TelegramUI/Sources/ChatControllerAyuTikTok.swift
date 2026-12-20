import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import UndoUI
import ChatInterfaceState
import LocalMediaResources
import SGStrings

extension ChatControllerImpl {
    func ayuSendTikTokLink(_ link: String) {
        let locale = self.presentationData.strings.baseLanguageCode
        AyuTikTokSendCenter.shared.start(link: link, completion: { [weak self] result in
            switch result {
            case let .success(video):
                guard let self else {
                    let _ = try? FileManager.default.removeItem(atPath: video.path)
                    return
                }
                self.ayuSendTikTokVideo(video, link: link)
            case let .failure(box):
                guard let self else {
                    return
                }
                let text: String
                switch box.error {
                case .photoPost:
                    text = i18n("Ayu.TikTok.ErrorPhoto", locale)
                case .notFound:
                    text = i18n("Ayu.TikTok.ErrorNotFound", locale)
                case .network:
                    text = i18n("Ayu.TikTok.ErrorNetwork", locale)
                }
                self.present(UndoOverlayController(presentationData: self.presentationData, content: .info(title: i18n("Ayu.TikTok.ErrorTitle", locale), text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }), in: .current)
            }
        })
    }

    private func ayuSendTikTokVideo(_ video: AyuTikTokDownloadedVideo, link: String) {
        let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max), size: video.size)
        self.context.engine.resources.moveResourceData(id: EngineMediaResource.Id(resource.id), fromTempPath: video.path)

        var previewRepresentations: [TelegramMediaImageRepresentation] = []
        if let thumbnail = video.thumbnail, let data = thumbnail.jpegData(compressionQuality: 0.6) {
            let thumbnailResource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max))
            self.context.engine.resources.storeResourceData(id: EngineMediaResource.Id(thumbnailResource.id), data: data)
            previewRepresentations.append(TelegramMediaImageRepresentation(dimensions: PixelDimensions(thumbnail.size), resource: thumbnailResource, progressiveSizes: [], immediateThumbnailData: nil, hasVideo: false, isPersonal: false))
        }

        let dimensions = PixelDimensions(width: Int32(video.dimensions.width), height: Int32(video.dimensions.height))
        let media = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)), partialReference: nil, resource: resource, previewRepresentations: previewRepresentations, videoThumbnails: [], immediateThumbnailData: nil, mimeType: "video/mp4", size: video.size, attributes: [.Video(duration: video.duration, size: dimensions, flags: [.supportsStreaming], preloadSize: nil, coverTime: nil, videoCodec: nil), .FileName(fileName: "tiktok_\(video.id).mp4")], alternativeRepresentations: [])

        let replyMessageSubject = self.presentationInterfaceState.interfaceState.replyMessageSubject
        let message: EnqueueMessage = .message(text: "", attributes: [], inlineStickers: [:], mediaReference: .standalone(media: media), threadId: self.chatLocation.threadId, replyToMessageId: replyMessageSubject?.subjectModel, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])

        self.updateChatPresentationInterfaceState(animated: true, interactive: false, { state in
            return state.updatedInterfaceState { interfaceState in
                var interfaceState = interfaceState.withUpdatedReplyMessageSubject(nil)
                if let updatedInput = ayuTikTokInputStateRemovingLink(interfaceState.composeInputState, link: link) {
                    interfaceState = interfaceState.withUpdatedComposeInputState(updatedInput)
                }
                return interfaceState
            }
        })
        let transformed = self.transformEnqueueMessages([message], silentPosting: self.presentationInterfaceState.interfaceState.silentPosting)
        self.sendMessages(transformed, media: true)
    }
}

func ayuTikTokInputStateRemovingLink(_ state: ChatTextInputState, link: String) -> ChatTextInputState? {
    let text = state.inputText
    let range = (text.string as NSString).range(of: link)
    guard range.location != NSNotFound else {
        return nil
    }
    let updated = NSMutableAttributedString(attributedString: text)
    updated.replaceCharacters(in: range, with: "")
    let trimmed = updated.string.trimmingCharacters(in: .whitespacesAndNewlines)
    if trimmed.isEmpty {
        return ChatTextInputState(inputText: NSAttributedString(string: ""))
    }
    while updated.string.hasPrefix(" ") || updated.string.hasPrefix("\n") {
        updated.deleteCharacters(in: NSRange(location: 0, length: 1))
    }
    while updated.string.hasSuffix(" ") || updated.string.hasSuffix("\n") {
        updated.deleteCharacters(in: NSRange(location: (updated.string as NSString).length - 1, length: 1))
    }
    return ChatTextInputState(inputText: updated)
}
