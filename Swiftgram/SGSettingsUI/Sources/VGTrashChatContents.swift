import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext

// MARK: VGram — one chat of "Deleted and edited": the stored deleted and edited messages of one chat, shown like
// a normal conversation (stickers, photos, videos, round videos, voice messages, files). Messages can be deleted
// from the journal one by one and their text changed on this device; the list updates live.
final class VGTrashChatContents: ChatCustomContentsProtocol, VGTitledChatContents {
    let kind: ChatCustomContentsKind = .hashTagSearch(publicPosts: false)
    let vgTitle: String
    let vgSubtitle: String?
    var vgIsJournal: Bool {
        return true
    }

    private let context: AccountContext
    private var messageIds: [EngineMessage.Id]
    private let viewPromise = Promise<(EngineRawMessageHistoryView, EngineViewUpdateType)>()

    var hashtagSearchResultsUpdate: ((SearchMessagesResult, SearchMessagesState)) -> Void = { _ in }

    init(context: AccountContext, title: String, subtitle: String?, messageIds: [EngineMessage.Id]) {
        self.context = context
        self.vgTitle = title
        self.vgSubtitle = subtitle
        self.messageIds = messageIds
        self.reload()
    }

    private func reload() {
        let context = self.context
        let ids = Array(Set(self.messageIds))
        let isFirst = Atomic<Bool>(value: true)
        self.viewPromise.set(context.engine.data.subscribe(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Messages.Message(id: $0) }))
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
            let first = isFirst.swap(false)
            return (view, first ? .Initial : .Generic)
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

    // MARK: VGram — "Delete" here takes the messages out of the journal only; the kept copies stay in the chat
    func deleteMessages(ids: [EngineMessage.Id]) {
        let removed = Set(ids)
        self.messageIds.removeAll(where: { removed.contains($0) })
        let _ = vgRemoveFromActivityLog(account: self.context.account, peerId: nil, messageIds: ids).start()
        self.reload()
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
