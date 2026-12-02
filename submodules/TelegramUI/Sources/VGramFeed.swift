// MARK: VGRAM — "Лента": all unread channel posts (and, if turned on, unread messages of chats) in one stream,
// newest at the bottom like a chat. Opening it marks nothing as read; a tap on a post's name opens its channel.
import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import SGSimpleSettings

final class VGFeedChatContents: ChatCustomContentsProtocol, VGTitledChatContents {
    let kind: ChatCustomContentsKind = .hashTagSearch(publicPosts: false)
    let vgTitle: String
    let vgSubtitle: String?
    let vgIsJournal: Bool = false

    private let context: AccountContext
    private let viewPromise = Promise<(EngineRawMessageHistoryView, EngineViewUpdateType)>()

    var hashtagSearchResultsUpdate: ((SearchMessagesResult, SearchMessagesState)) -> Void = { _ in }

    init(context: AccountContext, title: String, subtitle: String?) {
        self.context = context
        self.vgTitle = title
        self.vgSubtitle = subtitle

        let includeChats = UserDefaults.standard.bool(forKey: "vadogram.feedIncludeChats")
        self.viewPromise.set(context.engine.messages.vgUnreadFeedMessageIds(includeChats: includeChats)
        |> mapToSignal { ids -> Signal<(EngineRawMessageHistoryView, EngineViewUpdateType), NoError> in
            return context.engine.data.get(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Messages.Message(id: $0) }))
            |> map { result -> (EngineRawMessageHistoryView, EngineViewUpdateType) in
                var messages: [EngineMessage] = []
                for (_, message) in result {
                    if let message {
                        messages.append(message)
                    }
                }
                messages.sort(by: { lhs, rhs in
                    if lhs.timestamp != rhs.timestamp {
                        return lhs.timestamp < rhs.timestamp
                    }
                    return lhs.index < rhs.index
                })
                let entries = messages.map { message in
                    EngineRawMessageHistoryEntry(message: message._asMessage(), isRead: true, location: nil, monthLocation: nil, attributes: EngineRawMutableMessageHistoryEntryAttributes(authorIsContact: false))
                }
                let view = EngineRawMessageHistoryView(tag: nil, namespaces: .just(Set([Namespaces.Message.Cloud])), entries: entries, holeEarlier: false, holeLater: false, isLoading: false)
                return (view, .Initial)
            }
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

func vgOpenUnreadFeed(context: AccountContext, navigationController: NavigationController) {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let ru = presentationData.strings.baseLanguageCode.hasPrefix("ru")
    let contents = VGFeedChatContents(context: context, title: ru ? "Лента" : "Feed", subtitle: ru ? "непрочитанное в каналах" : "unread in channels")
    let chatController = context.sharedContext.makeChatController(context: context, chatLocation: .customChatContents, subject: .customChatContents(contents: contents), botStart: nil, mode: .standard(.default), params: nil)
    navigationController.pushViewController(chatController)
}
