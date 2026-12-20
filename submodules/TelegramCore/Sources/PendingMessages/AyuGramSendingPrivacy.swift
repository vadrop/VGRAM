import Foundation
import ImageIO
import Postbox
import SwiftSignalKit
import SGSimpleSettings

func ayuPrepareSendingPrivacy(account: Account, peerId: PeerId, messages: [(Bool, EnqueueMessage)]) -> Signal<[(Bool, EnqueueMessage)], NoError> {
    let extra = AyuGramSettings.shared.extra
    let strip = extra.stripMediaMetadata
    let rename = extra.randomFileNames
    let clean = extra.cleanTrackingLinks
    guard strip || rename || clean else {
        return .single(messages)
    }
    let mediaBox = account.postbox.mediaBox
    return Signal<[(Bool, EnqueueMessage)], NoError> { subscriber in
        let result = messages.map { transformed, message -> (Bool, EnqueueMessage) in
            var updated = message
            if clean {
                updated = AyuTrackingLinks.cleaned(updated)
            }
            if strip || rename {
                updated = AyuSendingFilePrivacy.updated(updated, mediaBox: mediaBox, strip: strip, rename: rename)
            }
            return (transformed, updated)
        }
        subscriber.putNext(result)
        subscriber.putCompletion()
        return EmptyDisposable
    }
    |> runOn(Queue.concurrentDefaultQueue())
}

enum AyuSendingFilePrivacy {
    static func updated(_ message: EnqueueMessage, mediaBox: MediaBox, strip: Bool, rename: Bool) -> EnqueueMessage {
        guard case let .message(text, attributes, inlineStickers, mediaReference, threadId, replyToMessageId, replyToStoryId, localGroupingKey, correlationId, bubbleUpEmojiOrStickersets) = message, let mediaReference, let file = mediaReference.media as? TelegramMediaFile else {
            return message
        }
        guard file.fileId.namespace == Namespaces.Media.LocalFile else {
            return message
        }
        let hasLocalData = file.resource is LocalFileReferenceMediaResource || file.resource is LocalFileMediaResource
        var updatedFile = file
        var changed = false
        if strip, hasLocalData, file.mimeType.lowercased().hasPrefix("image/"), let data = self.localData(file.resource, mediaBox: mediaBox), let cleaned = AyuImageMetadata.stripped(data) {
            let resource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max), size: Int64(cleaned.count))
            mediaBox.storeResourceData(resource.id, data: cleaned, synchronous: true)
            updatedFile = updatedFile.withUpdatedResource(resource).withUpdatedSize(Int64(cleaned.count))
            changed = true
        }
        if rename, !file.isMusic, !file.isVoice, !file.isInstantVideo, !file.isSticker, !file.isAnimatedSticker, !file.isVideoSticker, !file.isCustomEmoji {
            var fileAttributes = updatedFile.attributes
            var renamed = false
            for index in fileAttributes.indices {
                if case let .FileName(fileName) = fileAttributes[index] {
                    fileAttributes[index] = .FileName(fileName: self.randomName(keepingExtensionOf: fileName))
                    renamed = true
                }
            }
            if renamed {
                updatedFile = updatedFile.withUpdatedAttributes(fileAttributes)
                changed = true
            }
        }
        guard changed else {
            return message
        }
        return .message(text: text, attributes: attributes, inlineStickers: inlineStickers, mediaReference: .standalone(media: updatedFile), threadId: threadId, replyToMessageId: replyToMessageId, replyToStoryId: replyToStoryId, localGroupingKey: localGroupingKey, correlationId: correlationId, bubbleUpEmojiOrStickersets: bubbleUpEmojiOrStickersets)
    }

    private static func localData(_ resource: TelegramMediaResource, mediaBox: MediaBox) -> Data? {
        if let resource = resource as? LocalFileReferenceMediaResource {
            return try? Data(contentsOf: URL(fileURLWithPath: resource.localFilePath), options: .mappedIfSafe)
        }
        guard let path = mediaBox.completedResourceStoragePath(resource) else {
            return nil
        }
        return MediaBoxContent.read(path: path)
    }

    static func randomName(keepingExtensionOf fileName: String) -> String {
        let alphabet = Array("abcdefghijklmnopqrstuvwxyz0123456789")
        let base = String((0 ..< 8).map { _ in alphabet[Int.random(in: 0 ..< alphabet.count)] })
        let pathExtension = (fileName as NSString).pathExtension.lowercased()
        if pathExtension.isEmpty || pathExtension.count > 8 {
            return base
        }
        return base + "." + pathExtension
    }
}

enum AyuImageMetadata {
    static func stripped(_ data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), let type = CGImageSourceGetType(source) else {
            return nil
        }
        let count = CGImageSourceGetCount(source)
        guard count > 0 else {
            return nil
        }
        let orientation = (CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any])?[kCGImagePropertyOrientation as String]
        if count == 1, let result = self.copyWithoutMetadata(source: source, type: type, orientation: orientation) {
            return result
        }
        return self.rewriteWithoutMetadata(source: source, type: type, count: count, orientation: orientation)
    }

    private static func copyWithoutMetadata(source: CGImageSource, type: CFString, orientation: Any?) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, type, 1, nil) else {
            return nil
        }
        let metadata = CGImageMetadataCreateMutable()
        if let orientation {
            let _ = CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFOrientation, orientation as AnyObject)
        }
        let options: [String: Any] = [
            kCGImageDestinationMetadata as String: metadata,
            kCGImageDestinationMergeMetadata as String: false,
            kCGImageMetadataShouldExcludeGPS as String: true,
            kCGImageMetadataShouldExcludeXMP as String: true
        ]
        guard CGImageDestinationCopyImageSource(destination, source, options as CFDictionary, nil) else {
            return nil
        }
        return output as Data
    }

    private static func rewriteWithoutMetadata(source: CGImageSource, type: CFString, count: Int, orientation: Any?) -> Data? {
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, type, count, nil) else {
            return nil
        }
        let removed: [CFString] = [
            kCGImagePropertyGPSDictionary,
            kCGImagePropertyExifDictionary,
            kCGImagePropertyExifAuxDictionary,
            kCGImagePropertyTIFFDictionary,
            kCGImagePropertyIPTCDictionary,
            kCGImagePropertyMakerAppleDictionary,
            kCGImagePropertyMakerCanonDictionary,
            kCGImagePropertyMakerNikonDictionary,
            kCGImagePropertyMakerFujiDictionary,
            kCGImagePropertyMakerOlympusDictionary,
            kCGImagePropertyMakerPentaxDictionary,
            kCGImagePropertyMakerMinoltaDictionary,
            kCGImagePropertyDNGDictionary,
            kCGImagePropertyCIFFDictionary
        ]
        for index in 0 ..< count {
            var properties: [String: Any] = [:]
            for key in removed {
                properties[key as String] = NSNull()
            }
            if index == 0, let orientation {
                properties[kCGImagePropertyOrientation as String] = orientation
            }
            CGImageDestinationAddImageFromSource(destination, source, index, properties as CFDictionary)
        }
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        return output as Data
    }
}

enum AyuTrackingLinks {
    private static let trackingNames: Set<String> = [
        "fbclid", "gclid", "gclsrc", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "ysclid", "ttclid", "twclid",
        "igshid", "igsh", "mc_cid", "mc_eid", "_ga", "_gl", "_hsenc", "_hsmi", "mkt_tok", "oly_anon_id", "oly_enc_id",
        "vero_id", "vero_conv", "wickedid", "rb_clickid", "s_cid", "li_fat_id", "srsltid", "ref_src", "ref_url", "spm",
        "__s", "_branch_match_id", "_branch_referrer", "trk", "trackingid"
    ]

    private static let trackingPrefixes: [String] = ["utm_", "hsa_", "pk_", "mtm_", "ga_"]

    private static let hostNames: [String: Set<String>] = [
        "twitter.com": ["s", "t"],
        "x.com": ["s", "t"],
        "tiktok.com": ["_r", "_t", "is_from_webapp", "sender_device", "web_id", "share_app_id", "share_link_id"],
        "youtube.com": ["feature", "pp"],
        "youtu.be": ["feature", "pp"],
        "instagram.com": ["utm_source", "img_index"],
        "reddit.com": ["share_id", "rdt"],
        "amazon.com": ["ref_", "pd_rd_r", "pd_rd_w", "pd_rd_wg", "pf_rd_p", "pf_rd_r", "psc", "content-id"]
    ]

    static func cleaned(_ message: EnqueueMessage) -> EnqueueMessage {
        guard case let .message(text, attributes, inlineStickers, mediaReference, threadId, replyToMessageId, replyToStoryId, localGroupingKey, correlationId, bubbleUpEmojiOrStickersets) = message, !text.isEmpty else {
            return message
        }
        if attributes.contains(where: { $0 is RichTextMessageAttribute || $0 is OutgoingChatContextResultMessageAttribute }) {
            return message
        }
        let entityAttribute = attributes.first(where: { $0 is TextEntitiesMessageAttribute }) as? TextEntitiesMessageAttribute
        var entities = entityAttribute?.entities ?? []
        let codeRanges = entities.compactMap { entity -> Range<Int>? in
            switch entity.type {
            case .Code, .Pre:
                return entity.range
            default:
                return nil
            }
        }
        let mutableText = NSMutableString(string: text)
        var changed = false
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            let matches = detector.matches(in: text, options: [], range: NSRange(location: 0, length: mutableText.length))
            for match in matches.reversed() {
                let range = match.range
                let swiftRange = range.location ..< range.location + range.length
                if codeRanges.contains(where: { $0.overlaps(swiftRange) }) {
                    continue
                }
                let original = mutableText.substring(with: range)
                guard let replacement = self.cleanedURL(original) else {
                    continue
                }
                let newLength = (replacement as NSString).length
                mutableText.replaceCharacters(in: range, with: replacement)
                entities = entities.map { entity in
                    var entity = entity
                    entity.range = self.remap(entity.range, replacing: swiftRange, newLength: newLength)
                    return entity
                }
                changed = true
            }
        }
        for index in entities.indices {
            if case let .TextUrl(url) = entities[index].type, let cleanedUrl = self.cleanedURL(url) {
                entities[index].type = .TextUrl(url: cleanedUrl)
                changed = true
            }
        }
        guard changed else {
            return message
        }
        var updatedAttributes = attributes.filter { !($0 is TextEntitiesMessageAttribute) }
        let validEntities = entities.filter { !$0.range.isEmpty }
        if !validEntities.isEmpty {
            updatedAttributes.append(TextEntitiesMessageAttribute(entities: validEntities))
        }
        return .message(text: mutableText as String, attributes: updatedAttributes, inlineStickers: inlineStickers, mediaReference: mediaReference, threadId: threadId, replyToMessageId: replyToMessageId, replyToStoryId: replyToStoryId, localGroupingKey: localGroupingKey, correlationId: correlationId, bubbleUpEmojiOrStickersets: bubbleUpEmojiOrStickersets)
    }

    private static func remap(_ range: Range<Int>, replacing replaced: Range<Int>, newLength: Int) -> Range<Int> {
        let delta = newLength - replaced.count
        let newEnd = replaced.lowerBound + newLength
        func position(_ value: Int) -> Int {
            if value >= replaced.upperBound {
                return value + delta
            }
            if value <= replaced.lowerBound {
                return value
            }
            return min(value, newEnd)
        }
        let lower = position(range.lowerBound)
        let upper = max(lower, position(range.upperBound))
        return lower ..< upper
    }

    static func cleanedURL(_ string: String) -> String? {
        var base = Substring(string)
        var fragment: Substring = ""
        if let hashIndex = base.firstIndex(of: "#") {
            fragment = base[hashIndex...]
            base = base[..<hashIndex]
        }
        guard let questionIndex = base.firstIndex(of: "?") else {
            return nil
        }
        let prefix = base[..<questionIndex]
        let query = base[base.index(after: questionIndex)...]
        let host = self.host(of: prefix)
        let hostSpecific = self.hostNames.first(where: { host == $0.key || host.hasSuffix("." + $0.key) })?.value ?? []
        let isSpotifyOrYouTube = host.contains("spotify") || host.contains("youtube") || host.contains("youtu.be")
        let parts = query.split(separator: "&", omittingEmptySubsequences: false)
        let kept = parts.filter { part in
            let name = (part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? "").lowercased()
            if name.isEmpty {
                return !part.isEmpty
            }
            if name == "si" {
                return !isSpotifyOrYouTube
            }
            if self.trackingNames.contains(name) || hostSpecific.contains(name) {
                return false
            }
            if self.trackingPrefixes.contains(where: { name.hasPrefix($0) }) {
                return false
            }
            if host.contains("amazon.") && name.hasPrefix("ref_") {
                return false
            }
            return true
        }
        guard kept.count != parts.count else {
            return nil
        }
        var result = String(prefix)
        if !kept.isEmpty {
            result += "?" + kept.joined(separator: "&")
        }
        result += fragment
        return result
    }

    private static func host(of prefix: Substring) -> String {
        var rest = prefix
        if let schemeRange = rest.range(of: "://") {
            rest = rest[schemeRange.upperBound...]
        }
        if let slash = rest.firstIndex(where: { $0 == "/" }) {
            rest = rest[..<slash]
        }
        if let at = rest.lastIndex(of: "@") {
            rest = rest[rest.index(after: at)...]
        }
        if let colon = rest.firstIndex(of: ":") {
            rest = rest[..<colon]
        }
        var host = rest.lowercased()
        if host.hasPrefix("www.") {
            host.removeFirst(4)
        }
        if host.hasPrefix("m.") {
            host.removeFirst(2)
        }
        return host
    }
}
