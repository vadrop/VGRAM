// MARK: VGRAM — item 268: export messages.
// - Picked messages: the share button in selection mode opens «Картинкой, как скриншот» (the picked messages drawn as
//   they look in the chat, on the chat's wallpaper, one picture to save to Photos or send), «Текстом» (a .txt file) and
//   the usual share.
// - Whole chat: VGRAM first asks Telegram for the whole history, then makes a .zip: the readable text (vgram.txt), the
//   same chat in the layout Telegram's own chat import reads (_chat.txt) and the photos that are on this phone. The
//   archive opens in VGRAM («Открыть выгрузку»), and through the share sheet it can be imported into a chat.
// Nothing is uploaded anywhere by this code; every file goes to the share sheet, where the user picks what to do.
import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ChatMessageItemView
import ChatMessageBubbleItemNode
import ZipArchive
import AvatarNode

private func vgShareFiles(_ items: [Any], from controller: UIViewController) {
    let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
    let host = vgTopViewController() ?? controller
    if let popover = activity.popoverPresentationController {
        popover.sourceView = host.view
        popover.sourceRect = CGRect(x: host.view.bounds.midX, y: host.view.bounds.midY, width: 1.0, height: 1.0)
    }
    host.present(activity, animated: true)
}

private func vgSafeFileTitle(_ title: String) -> String {
    let safe = String(title.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }.map(Character.init)).trimmingCharacters(in: .whitespaces)
    return safe.isEmpty ? "chat" : String(safe.prefix(60))
}

private func vgMessageSummary(_ message: EngineMessage, ru: Bool) -> String {
    var parts: [String] = []
    for media in message.media {
        if media is TelegramMediaImage {
            parts.append(ru ? "Фото" : "Photo")
        } else if let file = media as? TelegramMediaFile {
            if file.isInstantVideo {
                parts.append(ru ? "Кружок" : "Round video")
            } else if file.isVoice {
                parts.append(ru ? "Голосовое сообщение" : "Voice message")
            } else if file.isSticker || file.isAnimatedSticker {
                parts.append(ru ? "Стикер" : "Sticker")
            } else if file.isVideo {
                parts.append(ru ? "Видео" : "Video")
            } else {
                parts.append(file.fileName ?? (ru ? "Файл" : "File"))
            }
        } else if media is TelegramMediaMap {
            parts.append(ru ? "Место" : "Location")
        } else if media is TelegramMediaContact {
            parts.append(ru ? "Контакт" : "Contact")
        } else if media is TelegramMediaPoll {
            parts.append(ru ? "Опрос" : "Poll")
        }
    }
    if !message.text.isEmpty {
        parts.append(message.text)
    }
    return parts.joined(separator: "\n")
}

// MARK: VGRAM — the export must always be readable: the glass bubbles of 13.5 are not caught by a snapshot, and a
// theme's "with wallpaper" fill can be the same colour as its text. Colours are taken from the theme and, where text
// and fill would be too close, the fill is moved to the opposite side of the text.
private func vgLuminance(_ color: UIColor) -> CGFloat {
    var r: CGFloat = 0.0, g: CGFloat = 0.0, b: CGFloat = 0.0, a: CGFloat = 0.0
    if !color.getRed(&r, green: &g, blue: &b, alpha: &a) {
        var w: CGFloat = 0.0
        color.getWhite(&w, alpha: &a)
        r = w; g = w; b = w
    }
    func channel(_ c: CGFloat) -> CGFloat {
        return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * channel(r) + 0.7152 * channel(g) + 0.0722 * channel(b)
}

private func vgContrast(_ a: UIColor, _ b: UIColor) -> CGFloat {
    let la = vgLuminance(a), lb = vgLuminance(b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}

struct VGExportBubbleColors {
    let fill: [UIColor]
    let text: UIColor
    let secondary: UIColor
    let accent: UIColor
}

func vgExportBubbleColors(theme: PresentationTheme, incoming: Bool) -> VGExportBubbleColors {
    let colors = incoming ? theme.chat.message.incoming : theme.chat.message.outgoing
    var text = colors.primaryTextColor.withAlphaComponent(1.0)
    var fill = colors.bubble.withWallpaper.fill.map { $0.withAlphaComponent(1.0) }
    if fill.isEmpty {
        fill = [theme.list.itemBlocksBackgroundColor.withAlphaComponent(1.0)]
    }
    let lightText = vgLuminance(text) > 0.4
    if fill.contains(where: { vgContrast($0, text) < 3.0 }) {
        if incoming {
            fill = [lightText ? UIColor(white: 0.16, alpha: 1.0) : UIColor(white: 1.0, alpha: 1.0)]
        } else {
            fill = [lightText ? UIColor(white: 0.08, alpha: 1.0) : UIColor(white: 0.93, alpha: 1.0)]
        }
    }
    if vgContrast(fill[0], text) < 3.0 {
        text = vgLuminance(fill[0]) > 0.4 ? .black : .white
    }
    let fillIsLight = vgLuminance(fill[0]) > 0.4
    var secondary = colors.secondaryTextColor.withAlphaComponent(1.0)
    if vgContrast(fill[0], secondary) < 2.2 {
        secondary = fillIsLight ? UIColor(white: 0.45, alpha: 1.0) : UIColor(white: 0.7, alpha: 1.0)
    }
    var accent = colors.accentTextColor.withAlphaComponent(1.0)
    if vgContrast(fill[0], accent) < 2.2 {
        accent = fillIsLight ? UIColor(rgb: 0x2481cc) : UIColor(rgb: 0x7ec4ff)
    }
    return VGExportBubbleColors(fill: fill, text: text, secondary: secondary, accent: accent)
}

private func vgIsPlainTextMessage(_ message: EngineMessage) -> Bool {
    for media in message.media {
        if media is TelegramMediaWebpage {
            continue
        }
        return false
    }
    return !message.text.isEmpty
}

private func vgReplyPreview(_ message: EngineMessage, ru: Bool) -> (String, String)? {
    let raw = message._asMessage()
    for attribute in raw.attributes {
        if let reply = attribute as? ReplyMessageAttribute {
            guard let replied = raw.associatedMessages[reply.messageId] else {
                return nil
            }
            let name = replied.author.flatMap { EnginePeer($0).compactDisplayTitle } ?? ""
            let text = vgMessageSummary(EngineMessage(replied), ru: ru).replacingOccurrences(of: "\n", with: " ")
            return (name, text)
        }
    }
    return nil
}

/// A message whose bubble is not on screen any more is drawn plainly in the chat's own bubble colours.
private func vgDrawnBubble(message: EngineMessage, width: CGFloat, theme: PresentationTheme, accountPeerId: EnginePeer.Id, showAuthor: Bool, ru: Bool) -> UIImage? {
    let incoming = message.effectivelyIncoming(accountPeerId)
    let colors = vgExportBubbleColors(theme: theme, incoming: incoming)
    let text = vgMessageSummary(message, ru: ru)
    if text.isEmpty {
        return nil
    }
    let maxBubbleWidth = floor(width * 0.78)
    let inset = UIEdgeInsets(top: 7.0, left: 12.0, bottom: 6.0, right: 12.0)
    let textWidth = maxBubbleWidth - inset.left - inset.right

    let body = NSAttributedString(string: text, attributes: [.font: UIFont.systemFont(ofSize: 17.0), .foregroundColor: colors.text])
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm"
    let time = NSAttributedString(string: formatter.string(from: Date(timeIntervalSince1970: Double(message.timestamp))), attributes: [.font: UIFont.systemFont(ofSize: 11.0), .foregroundColor: colors.secondary])
    var author: NSAttributedString?
    if showAuthor && incoming, let peer = message.author {
        author = NSAttributedString(string: peer.compactDisplayTitle, attributes: [.font: UIFont.systemFont(ofSize: 14.0, weight: .semibold), .foregroundColor: colors.accent])
    }
    var replyName: NSAttributedString?
    var replyText: NSAttributedString?
    if let (name, quoted) = vgReplyPreview(message, ru: ru) {
        replyName = NSAttributedString(string: name.isEmpty ? (ru ? "Ответ" : "Reply") : name, attributes: [.font: UIFont.systemFont(ofSize: 14.0, weight: .semibold), .foregroundColor: colors.accent])
        replyText = NSAttributedString(string: quoted, attributes: [.font: UIFont.systemFont(ofSize: 14.0), .foregroundColor: colors.text.withAlphaComponent(0.75)])
    }

    let bodySize = body.boundingRect(with: CGSize(width: textWidth, height: 10000.0), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil).integral.size
    let timeSize = time.size()
    let authorSize = author.map { $0.boundingRect(with: CGSize(width: textWidth, height: 40.0), options: [.usesLineFragmentOrigin], context: nil).integral.size } ?? .zero
    let replyInnerWidth = textWidth - 10.0
    let replyNameSize = replyName.map { $0.boundingRect(with: CGSize(width: replyInnerWidth, height: 20.0), options: [.usesLineFragmentOrigin], context: nil).integral.size } ?? .zero
    let replyTextSize = replyText.map { $0.boundingRect(with: CGSize(width: replyInnerWidth, height: 20.0), options: [.usesLineFragmentOrigin], context: nil).integral.size } ?? .zero
    let replyHeight: CGFloat = replyName != nil ? replyNameSize.height + replyTextSize.height + 8.0 : 0.0
    let replyWidth: CGFloat = replyName != nil ? max(replyNameSize.width, replyTextSize.width) + 16.0 : 0.0
    let contentWidth = max(bodySize.width, authorSize.width, timeSize.width, replyWidth)
    let bubbleWidth = min(maxBubbleWidth, contentWidth + inset.left + inset.right)
    let bubbleHeight = inset.top + (author != nil ? authorSize.height + 2.0 : 0.0) + (replyName != nil ? replyHeight + 4.0 : 0.0) + bodySize.height + 2.0 + timeSize.height + inset.bottom
    let size = CGSize(width: width, height: bubbleHeight + 4.0)

    let format = UIGraphicsImageRendererFormat()
    format.scale = UIScreen.main.scale
    format.opaque = false
    return UIGraphicsImageRenderer(size: size, format: format).image { rendererContext in
        let x = incoming ? 8.0 : width - 8.0 - bubbleWidth
        let bubbleRect = CGRect(x: x, y: 2.0, width: bubbleWidth, height: bubbleHeight)
        let path = UIBezierPath(roundedRect: bubbleRect, cornerRadius: min(17.0, bubbleRect.height / 2.0))
        if colors.fill.count > 1, let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.fill.map { $0.cgColor } as CFArray, locations: nil) {
            rendererContext.cgContext.saveGState()
            path.addClip()
            rendererContext.cgContext.drawLinearGradient(gradient, start: CGPoint(x: bubbleRect.midX, y: bubbleRect.minY), end: CGPoint(x: bubbleRect.midX, y: bubbleRect.maxY), options: [])
            rendererContext.cgContext.restoreGState()
        } else {
            colors.fill[0].setFill()
            path.fill()
        }
        var y = bubbleRect.minY + inset.top
        if let author {
            author.draw(in: CGRect(x: bubbleRect.minX + inset.left, y: y, width: textWidth, height: authorSize.height))
            y += authorSize.height + 2.0
        }
        if let replyName, let replyText {
            let replyRect = CGRect(x: bubbleRect.minX + inset.left, y: y, width: min(textWidth, bubbleWidth - inset.left - inset.right), height: replyHeight)
            colors.accent.withAlphaComponent(0.12).setFill()
            UIBezierPath(roundedRect: replyRect, cornerRadius: 6.0).fill()
            colors.accent.setFill()
            UIBezierPath(roundedRect: CGRect(x: replyRect.minX, y: replyRect.minY, width: 3.0, height: replyRect.height), cornerRadius: 1.5).fill()
            replyName.draw(in: CGRect(x: replyRect.minX + 9.0, y: replyRect.minY + 4.0, width: replyRect.width - 12.0, height: replyNameSize.height))
            replyText.draw(with: CGRect(x: replyRect.minX + 9.0, y: replyRect.minY + 4.0 + replyNameSize.height, width: replyRect.width - 12.0, height: replyTextSize.height), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            y += replyHeight + 4.0
        }
        body.draw(with: CGRect(x: bubbleRect.minX + inset.left, y: y, width: textWidth, height: bodySize.height), options: [.usesLineFragmentOrigin, .usesFontLeading], context: nil)
        y += bodySize.height + 2.0
        time.draw(at: CGPoint(x: bubbleRect.maxX - inset.right - timeSize.width, y: y))
    }
}

extension ChatControllerImpl {
    /// The share button in selection mode (item 268).
    func vgPresentSelectionShare(share: @escaping () -> Void) {
        guard let selectedIds = self.presentationInterfaceState.interfaceState.selectionState?.selectedIds, !selectedIds.isEmpty else {
            return
        }
        let ids = Array(selectedIds)
        let presentationData = self.presentationData
        let ru = presentationData.strings.baseLanguageCode == "ru"
        let actionSheet = ActionSheetController(presentationData: presentationData)
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: [
                ActionSheetTextItem(title: (ru ? "Выбрано сообщений: " : "Messages picked: ") + "\(ids.count)"),
                ActionSheetButtonItem(title: ru ? "Картинкой, как скриншот" : "As a picture, like a screenshot", action: { [weak self, weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    self?.vgExportSelectionPicture(ids: ids)
                }),
                // MARK: VGRAM — item 285: the same picture as a PDF, split into pages
                ActionSheetButtonItem(title: ru ? "PDF-файлом, как в чате" : "As a PDF, as in the chat", action: { [weak self, weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    self?.vgExportSelectionPicture(ids: ids, asPDF: true)
                }),
                ActionSheetButtonItem(title: ru ? "Текстом (файл .txt)" : "As text (.txt file)", action: { [weak self, weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    self?.vgExportSelectionText(ids: ids)
                }),
                ActionSheetButtonItem(title: ru ? "Поделиться сообщениями" : "Share messages", action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    share()
                })
            ]),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
            })])
        ])
        self.chatDisplayNode.dismissInput()
        self.present(actionSheet, in: .window(.root))
    }

    private func vgLeaveSelection() {
        self.updateChatPresentationInterfaceState(animated: true, interactive: true, { $0.updatedInterfaceState({ $0.withoutSelectionState() }) })
        self.chatDisplayNode.dismissInput()
    }

    func vgExportSelectionText(ids: [EngineMessage.Id]) {
        let ru = self.presentationData.strings.baseLanguageCode == "ru"
        let title = self.presentationInterfaceState.renderedPeer?.chatMainPeer.flatMap { EnginePeer($0).compactDisplayTitle } ?? "chat"
        let _ = (self.context.engine.messages.vgExportMessagesText(ids: ids, ru: ru)
        |> deliverOnMainQueue).startStandalone(next: { [weak self] text in
            guard let self else {
                return
            }
            self.vgLeaveSelection()
            let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("VGRAM " + vgSafeFileTitle(title) + (ru ? " сообщения" : " messages") + ".txt")
            try? text.data(using: .utf8)?.write(to: url, options: .atomic)
            vgShareFiles([url], from: self)
        })
    }

    func vgExportSelectionPicture(ids: [EngineMessage.Id], asPDF: Bool = false) {
        // The chat's avatar for the header on top of the picture
        let chatPeer = self.presentationInterfaceState.renderedPeer?.chatMainPeer.flatMap { EnginePeer($0) }
        let avatar: Signal<UIImage?, NoError>
        if let chatPeer {
            avatar = peerAvatarCompleteImage(account: self.context.account, peer: chatPeer, size: CGSize(width: 84.0, height: 84.0), font: avatarPlaceholderFont(size: 30.0))
            |> take(1)
            |> timeout(3.0, queue: Queue.mainQueue(), alternate: .single(nil))
        } else {
            avatar = .single(nil)
        }
        let _ = (combineLatest(self.context.engine.data.get(EngineDataMap(ids.map(TelegramEngine.EngineData.Item.Messages.Message.init)))
        |> map { messages -> [EngineMessage] in
            return messages.values.compactMap { $0 }.sorted(by: { $0.index < $1.index })
        }, avatar)
        |> deliverOnMainQueue).startStandalone(next: { [weak self] messages, avatarImage in
            guard let self, !messages.isEmpty else {
                return
            }
            self.vgLeaveSelection()
            // The bubbles settle without the selection circles first
            Queue.mainQueue().after(0.6) { [weak self] in
                self?.vgComposeSelectionPicture(messages: messages, chatPeer: chatPeer, avatar: avatarImage, asPDF: asPDF)
            }
        })
    }

    /// The header on top of the picture: who the conversation is with, like the top of the chat.
    private func vgPictureHeader(peer: EnginePeer?, avatar: UIImage?, messages: [EngineMessage], width: CGFloat) -> UIImage {
        let theme = self.presentationData.theme
        let ru = self.presentationData.strings.baseLanguageCode == "ru"
        let height: CGFloat = 68.0
        let title = peer?.compactDisplayTitle ?? ""
        var subtitle = ""
        if let peer, case .user = peer, let username = peer.addressName, !username.isEmpty {
            subtitle = "@" + username
        }
        if let first = messages.first, let last = messages.last {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
            formatter.dateFormat = "d MMMM yyyy"
            let from = formatter.string(from: Date(timeIntervalSince1970: Double(first.timestamp)))
            let to = formatter.string(from: Date(timeIntervalSince1970: Double(last.timestamp)))
            let dates = from == to ? from : from + " – " + to
            subtitle = subtitle.isEmpty ? dates : subtitle + " · " + dates
        }
        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            theme.rootController.navigationBar.opaqueBackgroundColor.setFill()
            context.fill(CGRect(x: 0.0, y: 0.0, width: width, height: height))
            theme.rootController.navigationBar.separatorColor.setFill()
            context.fill(CGRect(x: 0.0, y: height - 0.5, width: width, height: 0.5))
            let avatarRect = CGRect(x: 16.0, y: (height - 44.0) / 2.0, width: 44.0, height: 44.0)
            if let avatar {
                context.cgContext.saveGState()
                UIBezierPath(ovalIn: avatarRect).addClip()
                avatar.draw(in: avatarRect)
                context.cgContext.restoreGState()
            }
            let textX = avatar != nil ? avatarRect.maxX + 12.0 : 16.0
            let textWidth = width - textX - 16.0
            let titleString = NSAttributedString(string: title, attributes: [.font: UIFont.systemFont(ofSize: 17.0, weight: .semibold), .foregroundColor: theme.rootController.navigationBar.primaryTextColor])
            let subtitleString = NSAttributedString(string: subtitle, attributes: [.font: UIFont.systemFont(ofSize: 13.0), .foregroundColor: theme.rootController.navigationBar.secondaryTextColor])
            let titleHeight: CGFloat = 21.0
            let subtitleHeight: CGFloat = subtitle.isEmpty ? 0.0 : 17.0
            let top = (height - titleHeight - subtitleHeight) / 2.0
            titleString.draw(with: CGRect(x: textX, y: top, width: textWidth, height: titleHeight), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            if !subtitle.isEmpty {
                subtitleString.draw(with: CGRect(x: textX, y: top + titleHeight, width: textWidth, height: subtitleHeight), options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine], context: nil)
            }
        }
    }

    /// The messages in `wanted` that are on screen right now, each taken as it looks (item 268, 283, 286).
    func vgCaptureVisibleMessages(wanted: Set<EngineMessage.Id>, covered: inout Set<EngineMessage.Id>) -> [(EngineMessage.Index, UIImage)] {
        let presentationData = self.presentationData
        let accountPeerId = self.context.account.peerId
        var pieces: [(EngineMessage.Index, UIImage)] = []
        var coveredNow = covered
        self.chatDisplayNode.historyNode.forEachItemNode { itemNode in
            guard let itemNode = itemNode as? ChatMessageItemView, let item = itemNode.item else {
                return
            }
            let nodeMessages = item.content.map { $0.0 }
            guard nodeMessages.contains(where: { wanted.contains($0.id) }), !nodeMessages.allSatisfy({ coveredNow.contains($0.id) }) else {
                return
            }
            let view = itemNode.view
            let size = view.bounds.size
            guard size.width > 1.0, size.height > 1.0, view.window != nil else {
                return
            }
            // MARK: VGRAM — a text message is drawn by VGRAM itself, so its text is always readable on its bubble
            if nodeMessages.allSatisfy({ vgIsPlainTextMessage(EngineMessage($0)) }) {
                let isGroup = item.chatLocation.peerId?.namespace != Namespaces.Peer.CloudUser
                let ru = presentationData.strings.baseLanguageCode == "ru"
                for message in nodeMessages.sorted(by: { $0.index < $1.index }) where !coveredNow.contains(message.id) {
                    if let image = vgDrawnBubble(message: EngineMessage(message), width: size.width, theme: presentationData.theme, accountPeerId: accountPeerId, showAuthor: isGroup, ru: ru) {
                        pieces.append((message.index, image))
                    }
                    coveredNow.insert(message.id)
                }
                return
            }
            let format = UIGraphicsImageRendererFormat()
            format.scale = UIScreen.main.scale
            format.opaque = false
            // MARK: VGRAM — item 283: the glass bubble of your own messages is not caught by the snapshot (only its
            // text was), so the bubble's colour is drawn under it first
            var bubbleUnder: CGRect?
            var underIncoming = false
            if let bubbleNode = itemNode as? ChatMessageBubbleItemNode, let first = nodeMessages.first {
                bubbleUnder = bubbleNode.vgBubbleFrameInView
                underIncoming = first.effectivelyIncoming(accountPeerId)
            }
            let outgoingFill = vgExportBubbleColors(theme: presentationData.theme, incoming: underIncoming).fill
            let image = UIGraphicsImageRenderer(size: size, format: format).image { rendererContext in
                if let bubbleUnder, !outgoingFill.isEmpty {
                    let rect = bubbleUnder.insetBy(dx: 1.0, dy: 1.0)
                    let path = UIBezierPath(roundedRect: rect, cornerRadius: min(17.0, rect.height / 2.0))
                    rendererContext.cgContext.saveGState()
                    path.addClip()
                    if outgoingFill.count > 1, let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: outgoingFill.map { $0.withAlphaComponent(1.0).cgColor } as CFArray, locations: nil) {
                        rendererContext.cgContext.drawLinearGradient(gradient, start: CGPoint(x: rect.midX, y: rect.minY), end: CGPoint(x: rect.midX, y: rect.maxY), options: [])
                    } else {
                        outgoingFill[0].withAlphaComponent(1.0).setFill()
                        rendererContext.cgContext.fill(rect)
                    }
                    rendererContext.cgContext.restoreGState()
                }
                view.drawHierarchy(in: CGRect(origin: .zero, size: size), afterScreenUpdates: false)
            }
            let index = nodeMessages.map { $0.index }.min() ?? item.content.index
            pieces.append((index, image))
            for message in nodeMessages {
                coveredNow.insert(message.id)
            }
        }
        covered = coveredNow
        return pieces
    }

    private func vgComposeSelectionPicture(messages: [EngineMessage], chatPeer: EnginePeer?, avatar: UIImage?, asPDF: Bool = false) {
        let presentationData = self.presentationData
        let ru = presentationData.strings.baseLanguageCode == "ru"
        let accountPeerId = self.context.account.peerId
        let wanted = Set(messages.map { $0.id })
        let width = self.chatDisplayNode.historyNode.view.bounds.width > 1.0 ? self.chatDisplayNode.historyNode.view.bounds.width : self.view.bounds.width

        // Bubbles that are in the chat right now are taken as they look
        var covered = Set<EngineMessage.Id>()
        var pieces = self.vgCaptureVisibleMessages(wanted: wanted, covered: &covered)
        // The rest are drawn plainly
        let isGroup = self.presentationInterfaceState.renderedPeer?.peerId.namespace != Namespaces.Peer.CloudUser
        for message in messages where !covered.contains(message.id) {
            if let image = vgDrawnBubble(message: message, width: width, theme: presentationData.theme, accountPeerId: accountPeerId, showAuthor: isGroup, ru: ru) {
                pieces.append((message.index, image))
            }
        }
        guard !pieces.isEmpty else {
            return
        }
        pieces.sort(by: { $0.0 < $1.0 })

        let header = self.vgPictureHeader(peer: chatPeer, avatar: avatar, messages: messages, width: width)
        let padding: CGFloat = 12.0
        let contentHeight = pieces.reduce(0.0) { $0 + $1.1.size.height }
        let size = CGSize(width: width, height: header.size.height + contentHeight + padding * 2.0)
        // Keep the picture within what a phone can hold: at most 16 384 pixels high and 40 million pixels in all
        var scale = UIScreen.main.scale
        scale = min(scale, 16384.0 / size.height)
        scale = min(scale, sqrt(40_000_000.0 / (size.width * size.height)))
        scale = max(scale, 0.5)

        // The chat's wallpaper as it is on screen, stretched over the picture when it is not much taller than the screen
        var wallpaper: UIImage?
        let backgroundView = self.chatDisplayNode.backgroundNode.view
        if backgroundView.bounds.width > 1.0, backgroundView.bounds.height > 1.0, size.height <= backgroundView.bounds.height * 2.0 {
            let backgroundSize = backgroundView.bounds.size
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1.0
            wallpaper = UIGraphicsImageRenderer(size: backgroundSize, format: format).image { _ in
                backgroundView.drawHierarchy(in: CGRect(origin: .zero, size: backgroundSize), afterScreenUpdates: false)
            }
        }

        if asPDF {
            // Pages as tall as an A4 sheet is to its width; a message is not cut between pages
            let pageSize = CGSize(width: width, height: floor(width * 1.414))
            let drawBackground: (CGRect) -> Void = { pageRect in
                presentationData.theme.chatList.backgroundColor.setFill()
                UIRectFill(pageRect)
                if let wallpaper {
                    let ratio = max(pageRect.width / wallpaper.size.width, pageRect.height / wallpaper.size.height)
                    let drawSize = CGSize(width: wallpaper.size.width * ratio, height: wallpaper.size.height * ratio)
                    wallpaper.draw(in: CGRect(x: (pageRect.width - drawSize.width) / 2.0, y: (pageRect.height - drawSize.height) / 2.0, width: drawSize.width, height: drawSize.height))
                }
            }
            let title = chatPeer?.compactDisplayTitle ?? "chat"
            let safeTitle = String(title.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }.map(Character.init)).trimmingCharacters(in: .whitespaces)
            let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("VGRAM " + (safeTitle.isEmpty ? "chat" : safeTitle) + ".pdf")
            let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize))
            do {
                try renderer.writePDF(to: url, withActions: { context in
                    let pageRect = CGRect(origin: .zero, size: pageSize)
                    context.beginPage()
                    drawBackground(pageRect)
                    header.draw(at: .zero)
                    var y = header.size.height + padding
                    for (_, image) in pieces {
                        var drawSize = image.size
                        if drawSize.height > pageSize.height - padding * 2.0 {
                            let ratio = (pageSize.height - padding * 2.0) / drawSize.height
                            drawSize = CGSize(width: drawSize.width * ratio, height: drawSize.height * ratio)
                        }
                        if y + drawSize.height > pageSize.height - padding {
                            context.beginPage()
                            drawBackground(pageRect)
                            y = padding
                        }
                        image.draw(in: CGRect(x: 0.0, y: y, width: drawSize.width, height: drawSize.height))
                        y += drawSize.height
                    }
                })
                vgShareFiles([url], from: self)
            } catch {
            }
            return
        }

        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = true
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { context in
            presentationData.theme.chatList.backgroundColor.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            if let wallpaper {
                let ratio = max(size.width / wallpaper.size.width, size.height / wallpaper.size.height)
                let drawSize = CGSize(width: wallpaper.size.width * ratio, height: wallpaper.size.height * ratio)
                wallpaper.draw(in: CGRect(x: (size.width - drawSize.width) / 2.0, y: (size.height - drawSize.height) / 2.0, width: drawSize.width, height: drawSize.height))
            }
            header.draw(at: .zero)
            var y = header.size.height + padding
            for (_, image) in pieces {
                image.draw(in: CGRect(x: 0.0, y: y, width: image.size.width, height: image.size.height))
                y += image.size.height
            }
        }
        vgShareFiles([picture], from: self)
    }

    /// «Весь чат» in the chat export sheet (item 268): the whole history from Telegram, then a .zip to share.
    func vgExportWholeChat(peerId: EnginePeer.Id, period: VGExportPeriod? = nil) {
        let presentationData = self.presentationData
        let ru = presentationData.strings.baseLanguageCode == "ru"
        let context = self.context
        let title = self.presentationInterfaceState.renderedPeer?.chatMainPeer.flatMap { EnginePeer($0).compactDisplayTitle } ?? "chat"
        let alert = UIAlertController(title: ru ? "Экспорт чата" : "Exporting the chat", message: ru ? "Загружаю переписку…" : "Loading the history…", preferredStyle: .alert)
        let disposable = MetaDisposable()
        alert.addAction(UIAlertAction(title: presentationData.strings.Common_Cancel, style: .cancel, handler: { _ in
            disposable.dispose()
        }))
        (vgTopViewController() ?? self).present(alert, animated: true)

        let finish: (URL?) -> Void = { [weak self, weak alert] url in
            alert?.dismiss(animated: true, completion: {
                guard let self else {
                    return
                }
                if let url {
                    vgShareFiles([url], from: self)
                } else {
                    let failed = UIAlertController(title: nil, message: ru ? "Не получилось собрать архив." : "Could not make the archive.", preferredStyle: .alert)
                    failed.addAction(UIAlertAction(title: "OK", style: .default))
                    (vgTopViewController() ?? self).present(failed, animated: true)
                }
            })
        }
        let makeArchive: () -> Void = { [weak alert] in
            alert?.message = ru ? "Собираю архив…" : "Making the archive…"
            disposable.set((context.engine.messages.vgExportChatArchive(peerId: peerId, ru: ru, period: period)
            |> deliverOnMainQueue).startStrict(next: { content in
                Queue.concurrentDefaultQueue().async {
                    let url = vgWriteChatArchive(content: content, title: title)
                    Queue.mainQueue().async {
                        finish(url)
                    }
                }
            }))
        }
        disposable.set((context.engine.messages.vgLoadFullHistory(peerId: peerId, stopBefore: period?.from, waiting: { [weak alert] count in
            alert?.message = (ru ? "Жду ответ Telegram. Загружено: " : "Waiting for Telegram. Loaded: ") + String(count)
        })
        |> deliverOnMainQueue).startStrict(next: { [weak alert] count in
            alert?.message = (ru ? "Загружено сообщений: " : "Messages loaded: ") + "\(count)"
        }, error: { [weak alert] _ in
            alert?.message = ru ? "Не удалось загрузить всю историю. Проверь соединение и повтори экспорт." : "Incomplete history. Check your connection and retry."
        }, completed: {
            makeArchive()
        }))
    }
}

/// Writes the archive: _chat.txt (importable), vgram.txt (readable) and the photos, zipped. Runs off the main queue.
private func vgWriteChatArchive(content: VGChatArchiveContent, title: String) -> URL? {
    let fileManager = FileManager.default
    let temp = URL(fileURLWithPath: NSTemporaryDirectory())
    if let old = try? fileManager.contentsOfDirectory(atPath: temp.path) {
        for name in old where name.hasPrefix("vgram-export-") {
            try? fileManager.removeItem(at: temp.appendingPathComponent(name))
        }
    }
    let base = temp.appendingPathComponent("vgram-export-" + UUID().uuidString)
    let folder = base.appendingPathComponent("content")
    do {
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        try content.importable.data(using: .utf8)?.write(to: folder.appendingPathComponent("_chat.txt"), options: .atomic)
        try content.readable.data(using: .utf8)?.write(to: folder.appendingPathComponent("vgram.txt"), options: .atomic)
    } catch {
        return nil
    }
    for (name, path) in content.photos {
        try? fileManager.copyItem(atPath: path, toPath: folder.appendingPathComponent(name).path)
    }
    let zip = base.appendingPathComponent("VGRAM " + vgSafeFileTitle(title) + ".zip")
    guard SSZipArchive.createZipFile(atPath: zip.path, withContentsOfDirectory: folder.path) else {
        return nil
    }
    try? fileManager.removeItem(at: folder)
    return zip
}


// MARK: VGRAM — item 284: the export's period: today, yesterday, the last 7 or 30 days, or your own «с … по …»
extension ChatControllerImpl {
    func vgPresentExportPeriodPicker(peerId: EnginePeer.Id) {
        let ru = self.presentationData.strings.baseLanguageCode == "ru"
        self.vgPresentPeriodPicker(header: ru ? "За какой период выгрузить" : "Which period to export", allowWhole: true, completion: { [weak self] period, title in
            guard let self else {
                return
            }
            if let period {
                self.vgPresentChatExport(peerId: peerId, period: period, periodTitle: title)
            } else {
                self.vgPresentChatExport(peerId: peerId)
            }
        })
    }

    /// item 298: delete the messages of a period (for you; in a private chat also for the other person when you choose).
    func vgPresentDeletePeriod(peerId: EnginePeer.Id) {
        let ru = self.presentationData.strings.baseLanguageCode == "ru"
        self.vgPresentPeriodPicker(header: ru ? "За какой период удалить сообщения" : "Which period to delete", allowWhole: false, completion: { [weak self] period, title in
            guard let self, let period else {
                return
            }
            let context = self.context
            let presentationData = self.presentationData
            let alert = UIAlertController(title: ru ? "Удаление за период" : "Delete for a period", message: ru ? "Ищу сообщения…" : "Finding the messages…", preferredStyle: .alert)
            let disposable = MetaDisposable()
            alert.addAction(UIAlertAction(title: presentationData.strings.Common_Cancel, style: .cancel, handler: { _ in
                disposable.dispose()
            }))
            (vgTopViewController() ?? self).present(alert, animated: true)
            disposable.set((context.engine.messages.vgLoadFullHistory(peerId: peerId, stopBefore: period.from)
            |> mapToSignal { _ -> Signal<[EngineMessage], VGHistoryLoadError> in
                return .complete()
            }
            |> then(context.engine.messages.vgChatMessagesForPictures(peerId: peerId, period: period, limit: 50000) |> castError(VGHistoryLoadError.self))
            |> deliverOnMainQueue
            |> `catch` { [weak alert] _ -> Signal<[EngineMessage], NoError> in
                alert?.message = ru ? "Не удалось загрузить историю. Повтори позже." : "Could not load history. Try again later."
                return .complete()
            }
            |> deliverOnMainQueue).startStrict(next: { [weak alert] messages in
                guard let alert else {
                    return
                }
                let ids = messages.map(\.id)
                if ids.isEmpty {
                    alert.message = ru ? "За \(title ?? "этот период") сообщений нет." : "No messages in this period."
                    return
                }
                alert.message = ru ? "Сообщений за \(title ?? "период"): \(ids.count). Удалить их? Это нельзя отменить." : "\(ids.count) messages. Delete them? This can't be undone."
                alert.addAction(UIAlertAction(title: ru ? "Удалить у меня" : "Delete for me", style: .destructive, handler: { _ in
                    let _ = context.engine.messages.deleteMessagesInteractively(messageIds: ids, type: .forLocalPeer).startStandalone()
                }))
                if peerId.namespace == Namespaces.Peer.CloudUser {
                    alert.addAction(UIAlertAction(title: ru ? "Удалить у обоих" : "Delete for both", style: .destructive, handler: { _ in
                        let _ = context.engine.messages.deleteMessagesInteractively(messageIds: ids, type: .forEveryone).startStandalone()
                    }))
                }
            }))
        })
    }

    func vgPresentPeriodPicker(header: String, allowWhole: Bool, completion: @escaping (VGExportPeriod?, String?) -> Void) {
        let presentationData = self.presentationData
        let ru = presentationData.strings.baseLanguageCode == "ru"
        let calendar = Calendar.current
        let now = Date()
        let startOfToday = calendar.startOfDay(for: now)
        let pick: (Date?, Date?, String?) -> Void = { from, to, title in
            if let from, let to {
                completion((Int32(from.timeIntervalSince1970), Int32(to.timeIntervalSince1970)), title)
            } else {
                completion(nil, nil)
            }
        }
        let actionSheet = ActionSheetController(presentationData: presentationData)
        var items: [ActionSheetItem] = [ActionSheetTextItem(title: header)]
        var presets: [(String, Date?, Date?)] = allowWhole ? [(ru ? "Вся переписка" : "The whole chat", nil, nil)] : []
        presets += [
            (ru ? "Сегодня" : "Today", startOfToday, now),
            (ru ? "Вчера" : "Yesterday", calendar.date(byAdding: .day, value: -1, to: startOfToday), startOfToday.addingTimeInterval(-1.0)),
            (ru ? "Последние 7 дней" : "Last 7 days", calendar.date(byAdding: .day, value: -6, to: startOfToday), now),
            (ru ? "Последние 30 дней" : "Last 30 days", calendar.date(byAdding: .day, value: -29, to: startOfToday), now)
        ]
        for (title, from, to) in presets {
            items.append(ActionSheetButtonItem(title: title, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
                pick(from, to, from == nil ? nil : title.lowercased())
            }))
        }
        items.append(ActionSheetButtonItem(title: ru ? "Свой период (с … по …)" : "Custom (from … to …)", action: { [weak actionSheet, weak self] in
            actionSheet?.dismissAnimated()
            guard let self else {
                return
            }
            let picker = VGExportPeriodController(ru: ru, isDark: presentationData.theme.overallDarkAppearance, from: startOfToday, to: now, done: { from, to in
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
                formatter.dateFormat = "d MMM yyyy, HH:mm"
                pick(from, to, formatter.string(from: from) + " – " + formatter.string(from: to))
            })
            let navigation = UINavigationController(rootViewController: picker)
            navigation.overrideUserInterfaceStyle = presentationData.theme.overallDarkAppearance ? .dark : .light
            (vgTopViewController() ?? self).present(navigation, animated: true)
        }))
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, action: { [weak actionSheet] in
                actionSheet?.dismissAnimated()
            })])
        ])
        self.present(actionSheet, in: .window(.root))
    }
}

/// «с … по …»: two date-and-time pickers.
private final class VGExportPeriodController: UIViewController {
    private let ru: Bool
    private let fromPicker = UIDatePicker()
    private let toPicker = UIDatePicker()
    private let done: (Date, Date) -> Void

    init(ru: Bool, isDark: Bool, from: Date, to: Date, done: @escaping (Date, Date) -> Void) {
        self.ru = ru
        self.done = done
        super.init(nibName: nil, bundle: nil)
        self.overrideUserInterfaceStyle = isDark ? .dark : .light
        self.title = ru ? "Период" : "Period"
        for picker in [self.fromPicker, self.toPicker] {
            picker.datePickerMode = .dateAndTime
            picker.preferredDatePickerStyle = .compact
            picker.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
            picker.maximumDate = Date()
        }
        self.fromPicker.date = from
        self.toPicker.date = to
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        self.view.backgroundColor = .systemGroupedBackground
        self.navigationItem.leftBarButtonItem = UIBarButtonItem(barButtonSystemItem: .cancel, target: self, action: #selector(self.cancelPressed))
        self.navigationItem.rightBarButtonItem = UIBarButtonItem(title: self.ru ? "Выгрузить" : "Export", style: .done, target: self, action: #selector(self.donePressed))

        func row(_ title: String, _ picker: UIDatePicker) -> UIView {
            let label = UILabel()
            label.text = title
            label.font = UIFont.systemFont(ofSize: 17.0)
            let stack = UIStackView(arrangedSubviews: [label, picker])
            stack.axis = .horizontal
            stack.alignment = .center
            stack.spacing = 12.0
            stack.isLayoutMarginsRelativeArrangement = true
            stack.layoutMargins = UIEdgeInsets(top: 10.0, left: 16.0, bottom: 10.0, right: 16.0)
            stack.backgroundColor = .secondarySystemGroupedBackground
            stack.layer.cornerRadius = 12.0
            return stack
        }
        let hint = UILabel()
        hint.text = self.ru ? "В выгрузку попадут сообщения с первой даты и времени по вторую." : "The export holds the messages from the first date and time to the second."
        hint.font = UIFont.systemFont(ofSize: 13.0)
        hint.textColor = .secondaryLabel
        hint.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [row(self.ru ? "С" : "From", self.fromPicker), row(self.ru ? "По" : "To", self.toPicker), hint])
        stack.axis = .vertical
        stack.spacing = 12.0
        stack.translatesAutoresizingMaskIntoConstraints = false
        self.view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.leadingAnchor, constant: 16.0),
            stack.trailingAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.trailingAnchor, constant: -16.0),
            stack.topAnchor.constraint(equalTo: self.view.safeAreaLayoutGuide.topAnchor, constant: 20.0)
        ])
    }

    @objc private func cancelPressed() {
        self.dismiss(animated: true)
    }

    @objc private func donePressed() {
        var from = self.fromPicker.date
        var to = self.toPicker.date
        if from > to {
            swap(&from, &to)
        }
        let done = self.done
        self.dismiss(animated: true, completion: {
            done(from, to)
        })
    }
}


/// MARK: VGRAM — item 285: the readable export text as a PDF (A4 pages, the chat's name on top).
func vgWriteTextPDF(text: String, title: String) -> URL? {
    let pageRect = CGRect(x: 0.0, y: 0.0, width: 595.0, height: 842.0)
    let formatter = UISimpleTextPrintFormatter(text: text)
    formatter.font = UIFont.systemFont(ofSize: 11.0)
    formatter.perPageContentInsets = UIEdgeInsets(top: 40.0, left: 40.0, bottom: 40.0, right: 40.0)
    let printRenderer = UIPrintPageRenderer()
    printRenderer.addPrintFormatter(formatter, startingAtPageAt: 0)
    printRenderer.setValue(NSValue(cgRect: pageRect), forKey: "paperRect")
    printRenderer.setValue(NSValue(cgRect: pageRect), forKey: "printableRect")
    let data = NSMutableData()
    UIGraphicsBeginPDFContextToData(data, pageRect, nil)
    printRenderer.prepare(forDrawingPages: NSRange(location: 0, length: printRenderer.numberOfPages))
    let bounds = UIGraphicsGetPDFContextBounds()
    for index in 0 ..< printRenderer.numberOfPages {
        UIGraphicsBeginPDFPage()
        printRenderer.drawPage(at: index, in: bounds)
    }
    UIGraphicsEndPDFContext()
    let safeTitle = String(title.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }.map(Character.init)).trimmingCharacters(in: .whitespaces)
    let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("VGRAM " + (safeTitle.isEmpty ? "chat" : safeTitle) + ".pdf")
    do {
        try (data as Data).write(to: url, options: .atomic)
        return url
    } catch {
        return nil
    }
}


// MARK: VGRAM — item 286: the whole chat (or a period of it) the way it looks in the chat: bubbles, wallpaper, stickers
// and photos, at the screen's full resolution. VGRAM loads the history, then goes through the chat from the oldest
// message and takes each message as it is drawn. Out comes a PDF of screen-sized pages, or the pages as pictures.
extension ChatControllerImpl {
    func vgExportChatVisual(peerId: EnginePeer.Id, period: VGExportPeriod?, asPDF: Bool) {
        let presentationData = self.presentationData
        let ru = presentationData.strings.baseLanguageCode == "ru"
        let context = self.context
        let limit = 2000
        let alert = UIAlertController(title: ru ? "Экспорт чата" : "Exporting the chat", message: ru ? "Загружаю переписку…" : "Loading the history…", preferredStyle: .alert)
        let disposable = MetaDisposable()
        var cancelled = false
        alert.addAction(UIAlertAction(title: presentationData.strings.Common_Cancel, style: .cancel, handler: { _ in
            cancelled = true
            disposable.dispose()
        }))
        (vgTopViewController() ?? self).present(alert, animated: true)

        let chatPeer = self.presentationInterfaceState.renderedPeer?.chatMainPeer.flatMap { EnginePeer($0) }
        let start: () -> Void = { [weak self, weak alert] in
            guard let self, !cancelled else {
                return
            }
            alert?.message = ru ? "Собираю сообщения…" : "Collecting the messages…"
            let avatar: Signal<UIImage?, NoError>
            if let chatPeer {
                avatar = peerAvatarCompleteImage(account: context.account, peer: chatPeer, size: CGSize(width: 84.0, height: 84.0), font: avatarPlaceholderFont(size: 30.0))
                |> take(1)
                |> timeout(3.0, queue: Queue.mainQueue(), alternate: .single(nil))
            } else {
                avatar = .single(nil)
            }
            disposable.set((combineLatest(context.engine.messages.vgChatMessagesForPictures(peerId: peerId, period: period, limit: limit), avatar)
            |> deliverOnMainQueue).startStrict(next: { [weak self, weak alert] messages, avatarImage in
                guard let self, !cancelled else {
                    return
                }
                guard !messages.isEmpty else {
                    alert?.message = ru ? "За этот период сообщений нет." : "No messages in this period."
                    return
                }
                self.vgWalkChat(messages: messages, alert: alert, isCancelled: { cancelled }, completion: { [weak self, weak alert] pieces in
                    guard let self, !cancelled else {
                        return
                    }
                    alert?.message = ru ? "Собираю файл…" : "Making the file…"
                    let output = self.vgVisualExportOutput(pieces: pieces, messages: messages, chatPeer: chatPeer, avatar: avatarImage, asPDF: asPDF)
                    alert?.dismiss(animated: true, completion: { [weak self] in
                        guard let self, !output.isEmpty else {
                            return
                        }
                        vgShareFiles(output, from: self)
                    })
                })
            }))
        }
        disposable.set((context.engine.messages.vgLoadFullHistory(peerId: peerId, stopBefore: period?.from, waiting: { [weak alert] count in
            alert?.message = (ru ? "Жду ответ Telegram. Загружено: " : "Waiting for Telegram. Loaded: ") + String(count)
        })
        |> deliverOnMainQueue).startStrict(next: { [weak alert] count in
            alert?.message = (ru ? "Загружено сообщений: " : "Messages loaded: ") + "\(count)"
        }, error: { [weak alert] _ in
            alert?.message = ru ? "Не удалось загрузить всю историю. Проверь соединение и повтори экспорт." : "Incomplete history. Check your connection and retry."
        }, completed: {
            start()
        }))
    }

    /// Goes to the oldest message not taken yet, waits for it to be drawn, takes everything on screen; again and again.
    private func vgWalkChat(messages: [EngineMessage], alert: UIAlertController?, isCancelled: @escaping () -> Bool, completion: @escaping ([(EngineMessage.Index, UIImage)]) -> Void) {
        let ru = self.presentationData.strings.baseLanguageCode == "ru"
        let wanted = Set(messages.map { $0.id })
        var covered = Set<EngineMessage.Id>()
        var skipped = Set<EngineMessage.Id>()
        var pieces: [(EngineMessage.Index, UIImage)] = []
        var attempts: [EngineMessage.Id: Int] = [:]

        func next() {
            if isCancelled() {
                return
            }
            guard let target = messages.first(where: { !covered.contains($0.id) && !skipped.contains($0.id) }) else {
                completion(pieces)
                return
            }
            alert?.message = (ru ? "Снимаю сообщения: " : "Taking the messages: ") + "\(covered.count + skipped.count) / \(messages.count)"
            self.navigateToMessage(from: nil, to: .index(target.index), scrollPosition: .bottom(0.0), rememberInStack: false, forceInCurrentChat: true, animated: false, completion: nil)
            Queue.mainQueue().after(0.8, { [weak self] in
                guard let self, !isCancelled() else {
                    return
                }
                pieces.append(contentsOf: self.vgCaptureVisibleMessages(wanted: wanted, covered: &covered))
                if !covered.contains(target.id) {
                    let count = (attempts[target.id] ?? 0) + 1
                    attempts[target.id] = count
                    if count >= 2 {
                        skipped.insert(target.id)
                    }
                }
                next()
            })
        }
        next()
    }

    /// Screen-sized pages (the chat's header on the first one, the wallpaper under every one); a message is never cut.
    private func vgVisualExportOutput(pieces: [(EngineMessage.Index, UIImage)], messages: [EngineMessage], chatPeer: EnginePeer?, avatar: UIImage?, asPDF: Bool) -> [Any] {
        let presentationData = self.presentationData
        let ru = presentationData.strings.baseLanguageCode == "ru"
        let width = self.chatDisplayNode.historyNode.view.bounds.width > 1.0 ? self.chatDisplayNode.historyNode.view.bounds.width : self.view.bounds.width
        let screenHeight = max(600.0, self.view.bounds.height)
        let padding: CGFloat = 12.0
        var sorted = pieces.sorted(by: { $0.0 < $1.0 })
        // Messages that could not be taken from the screen are drawn plainly in their place
        let taken = Set(pieces.map { $0.0.id })
        let isGroup = self.presentationInterfaceState.renderedPeer?.peerId.namespace != Namespaces.Peer.CloudUser
        for message in messages where !taken.contains(message.id) {
            if let image = vgDrawnBubble(message: message, width: width, theme: presentationData.theme, accountPeerId: self.context.account.peerId, showAuthor: isGroup, ru: ru) {
                sorted.append((message.index, image))
            }
        }
        sorted.sort(by: { $0.0 < $1.0 })
        if sorted.isEmpty {
            return []
        }

        var wallpaper: UIImage?
        let backgroundView = self.chatDisplayNode.backgroundNode.view
        if backgroundView.bounds.width > 1.0, backgroundView.bounds.height > 1.0 {
            let backgroundSize = backgroundView.bounds.size
            let format = UIGraphicsImageRendererFormat()
            format.scale = UIScreen.main.scale
            wallpaper = UIGraphicsImageRenderer(size: backgroundSize, format: format).image { _ in
                backgroundView.drawHierarchy(in: CGRect(origin: .zero, size: backgroundSize), afterScreenUpdates: false)
            }
        }
        let header = self.vgPictureHeader(peer: chatPeer, avatar: avatar, messages: messages, width: width)
        let pageSize = CGSize(width: width, height: screenHeight)

        // Split into pages
        var pages: [[(CGFloat, UIImage)]] = [[]]
        var y = header.size.height + padding
        for (_, image) in sorted {
            var image = image
            if image.size.height > pageSize.height - padding * 2.0 {
                let ratio = (pageSize.height - padding * 2.0) / image.size.height
                let size = CGSize(width: image.size.width * ratio, height: image.size.height * ratio)
                let format = UIGraphicsImageRendererFormat()
                format.scale = image.scale
                format.opaque = false
                image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                    image.draw(in: CGRect(origin: .zero, size: size))
                }
            }
            if y + image.size.height > pageSize.height - padding, !(pages.last?.isEmpty ?? true) {
                pages.append([])
                y = padding
            }
            pages[pages.count - 1].append((y, image))
            y += image.size.height
        }

        let drawPage: (Int, [(CGFloat, UIImage)]) -> Void = { index, items in
            let pageRect = CGRect(origin: .zero, size: pageSize)
            presentationData.theme.chatList.backgroundColor.setFill()
            UIRectFill(pageRect)
            if let wallpaper {
                let ratio = max(pageRect.width / wallpaper.size.width, pageRect.height / wallpaper.size.height)
                let drawSize = CGSize(width: wallpaper.size.width * ratio, height: wallpaper.size.height * ratio)
                wallpaper.draw(in: CGRect(x: (pageRect.width - drawSize.width) / 2.0, y: (pageRect.height - drawSize.height) / 2.0, width: drawSize.width, height: drawSize.height))
            }
            if index == 0 {
                header.draw(at: .zero)
            }
            for (y, image) in items {
                image.draw(in: CGRect(x: 0.0, y: y, width: image.size.width, height: image.size.height))
            }
        }

        let title = chatPeer?.compactDisplayTitle ?? "chat"
        let safeTitle = String(title.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) || $0 == " " }.map(Character.init)).trimmingCharacters(in: .whitespaces)
        let baseName = "VGRAM " + (safeTitle.isEmpty ? "chat" : safeTitle)
        let folder = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("vgram-pages-" + UUID().uuidString)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        if asPDF {
            let url = folder.appendingPathComponent(baseName + ".pdf")
            let renderer = UIGraphicsPDFRenderer(bounds: CGRect(origin: .zero, size: pageSize))
            do {
                try renderer.writePDF(to: url, withActions: { context in
                    for (index, items) in pages.enumerated() {
                        context.beginPage()
                        drawPage(index, items)
                    }
                })
                return [url]
            } catch {
                return []
            }
        }
        // Pictures: one PNG per page at the screen's full resolution, in a .zip when there are many
        let format = UIGraphicsImageRendererFormat()
        format.scale = UIScreen.main.scale
        format.opaque = true
        var urls: [URL] = []
        for (index, items) in pages.enumerated() {
            let image = UIGraphicsImageRenderer(size: pageSize, format: format).image { _ in
                drawPage(index, items)
            }
            let url = folder.appendingPathComponent(baseName + String(format: " %03d.png", index + 1))
            if let data = image.pngData(), (try? data.write(to: url, options: .atomic)) != nil {
                urls.append(url)
            }
        }
        if urls.count > 30 {
            let zipUrl = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(baseName + (ru ? " скриншоты.zip" : " screenshots.zip"))
            try? FileManager.default.removeItem(at: zipUrl)
            if SSZipArchive.createZipFile(atPath: zipUrl.path, withContentsOfDirectory: folder.path) {
                return [zipUrl]
            }
        }
        return urls
    }
}
