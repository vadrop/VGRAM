import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext

// MARK: VGram — one chat of "Deleted and edited": the stored deleted and edited messages of one chat, shown like
// a normal conversation (stickers, photos, videos, round videos, voice messages, files). Read-only.
final class VGTrashChatContents: ChatCustomContentsProtocol, VGTitledChatContents {
    let kind: ChatCustomContentsKind = .hashTagSearch(publicPosts: false)
    let vgTitle: String
    let vgSubtitle: String?

    private let context: AccountContext
    private let messageIds: [EngineMessage.Id]
    private let viewPromise = Promise<(EngineRawMessageHistoryView, EngineViewUpdateType)>()

    var hashtagSearchResultsUpdate: ((SearchMessagesResult, SearchMessagesState)) -> Void = { _ in }

    init(context: AccountContext, title: String, subtitle: String?, messageIds: [EngineMessage.Id]) {
        self.context = context
        self.vgTitle = title
        self.vgSubtitle = subtitle
        self.messageIds = messageIds

        let ids = Array(Set(messageIds))
        self.viewPromise.set(context.engine.data.get(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Messages.Message(id: $0) }))
        |> map { result -> (EngineRawMessageHistoryView, EngineViewUpdateType) in
            var messages: [EngineMessage] = []
            for (_, message) in result {
                if let message {
                    messages.append(message)
                }
            }
            messages.sort(by: { $0.index < $1.index })
            let entries = messages.map { message in
                EngineRawMessageHistoryEntry(message: message._asMessage(), isRead: true, location: nil, monthLocation: nil, attributes: EngineRawMutableMessageHistoryEntryAttributes(authorIsContact: false))
            }
            let view = EngineRawMessageHistoryView(tag: nil, namespaces: .just(Set([Namespaces.Message.Cloud, Namespaces.Message.Local])), entries: entries, holeEarlier: false, holeLater: false, isLoading: false)
            return (view, .Initial)
        })
    }

    var historyView: Signal<(EngineRawMessageHistoryView, EngineViewUpdateType), NoError> {
        return self.viewPromise.get()
    }

    var messageLimit: Int? {
        return nil
    }

    func enqueueMessages(messages: [EnqueueMessage]) {
    }

    func deleteMessages(ids: [EngineMessage.Id]) {
    }

    func editMessage(id: EngineMessage.Id, text: String, media: RequestEditMessageMedia, entities: TextEntitiesMessageAttribute?, webpagePreviewAttribute: WebpagePreviewMessageAttribute?, disableUrlPreview: Bool) {
    }

    func quickReplyUpdateShortcut(value: String) {
    }

    func businessLinkUpdate(message: String, entities: [MessageTextEntity], title: String?) {
    }

    func loadMore() {
    }

    func hashtagSearchUpdate(query: String) {
    }
}
