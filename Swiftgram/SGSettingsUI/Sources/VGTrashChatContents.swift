import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext
import SGStrings
import Display
import PresentationDataUtils
import TelegramPresentationData

// The journal and its single-message previews share the native history renderer.
final class VGTrashChatContents: ChatCustomContentsProtocol, VGTitledChatContents, VGJournalFilterableContents {
    private enum Filter: Int, CaseIterable { case all, deleted, edited, expired }
    private let filter = ValuePromise<Filter>(.all, ignoreRepeated: true)
    private var selectedFilter: Filter = .all
    private(set) var vgCanFilter = false

    func vgPresentFilter(in controller: ViewController) {
        guard self.vgCanFilter else { return }
        let ru = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode.hasPrefix("ru") }
        let titles = ru ? ["Все", "Удалённые", "Изменённые", "Истёкшие"] : ["All", "Deleted", "Edited", "Expired"]
        var actions = Filter.allCases.map { option in
            TextAlertAction(type: .genericAction, title: (self.selectedFilter == option ? "✓  " : "") + titles[option.rawValue], action: { [weak self] in
                self?.selectedFilter = option
                self?.filter.set(option)
            })
        }
        actions.append(TextAlertAction(type: .genericAction, title: ru ? "Отмена" : "Cancel", action: {}))
        controller.present(textAlertController(context: context, title: ru ? "Показать" : "Show", text: "", actions: actions, actionLayout: .vertical), in: .window(.root), with: nil)
    }

    let kind: ChatCustomContentsKind = .hashTagSearch(publicPosts: false)
    let vgTitle: String
    let vgSubtitle: String?
    var vgIsJournal: Bool {
        return true
    }

    private let context: AccountContext
    private var messageIds: [EngineMessage.Id]
    private var journalEntries: [EngineMessage.Id: VGJournalBubble]?

    private let viewPromise = Promise<(EngineRawMessageHistoryView, EngineViewUpdateType)>()

    var hashtagSearchResultsUpdate: ((SearchMessagesResult, SearchMessagesState)) -> Void = { _ in }

    init(context: AccountContext, title: String, subtitle: String?, messageIds: [EngineMessage.Id]) {
        self.context = context
        self.vgTitle = title
        self.vgSubtitle = subtitle
        self.messageIds = messageIds
        self.reload()
    }

    init(context: AccountContext, title: String, peerId: EnginePeer.Id, deletedOnly: Bool) {
        self.context = context
        self.vgTitle = title
        self.messageIds = []
        self.journalEntries = [:]
        let lang = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode }
        let ru = lang.hasPrefix("ru")
        self.vgSubtitle = deletedOnly ? (ru ? "Удалённые сообщения" : "Deleted messages") : (ru ? "Архив сообщений" : "Message journal")
        // The profile-specific Deleted Messages shortcut stays deletion-only; the full archive has all four filters.
        self.vgCanFilter = !deletedOnly
        self.selectedFilter = deletedOnly ? .deleted : .all
        self.filter.set(self.selectedFilter)
        let first = Atomic<Bool>(value: true)
        let bubbles = vgJournalBubbles(account: context.account, peerId: peerId, deletedOnly: deletedOnly, ru: ru, mediaLabel: { kind in
            i18n(kind.isEmpty ? "DeletedLog.NoText" : "DeletedLog.Media.\(kind)", lang)
        })
        self.viewPromise.set(combineLatest(bubbles, self.filter.get())
        |> deliverOnMainQueue
        |> map { [weak self] items, filter -> (EngineRawMessageHistoryView, EngineViewUpdateType) in
            let visible = items.filter { item in
                switch filter {
                case .all: return true
                case .deleted: return item.kind == .deletionDetected
                case .edited: return item.kind == .edited
                case .expired: return item.kind == .expirationDetected
                }
            }
            var byId: [EngineMessage.Id: VGJournalBubble] = [:]
            let entries = visible.map { item -> EngineRawMessageHistoryEntry in
                byId[item.message.id] = item
                return EngineRawMessageHistoryEntry(message: item.message, isRead: true, location: nil, monthLocation: nil, attributes: EngineRawMutableMessageHistoryEntryAttributes(authorIsContact: false))
            }
            self?.journalEntries = byId
            let view = EngineRawMessageHistoryView(tag: nil, namespaces: .just(Set([Namespaces.Message.Cloud, Namespaces.Message.Local])), entries: entries, holeEarlier: false, holeLater: false, isLoading: false)
            return (view, first.swap(false) ? .Initial : .Generic)
        })
    }

    private func reload() {
        let context = self.context
        let ids = Array(Set(self.messageIds))
        var loaded: [EngineMessage.Id: EngineMessage] = [:]
        let isFirst = Atomic<Bool>(value: true)
        self.viewPromise.set(context.engine.data.subscribe(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Messages.Message(id: $0) }))
        |> map { result -> (EngineRawMessageHistoryView, EngineViewUpdateType) in
            for (_, message) in result {
                if let message {
                    loaded[message.id] = message
                }
            }
            let messages = loaded.values.sorted(by: { $0.index < $1.index })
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

    // Journal deletion is explicit and revision-specific in the parent timeline.
    func deleteMessages(ids: [EngineMessage.Id]) {
        if let journalEntries {
            for id in Set(ids) {
                guard let item = journalEntries[id] else { continue }
                let _ = vgRemoveJournalEntry(account: context.account, id: item.source, revision: item.revision).start()
            }
            return
        }
        let removed = Set(ids)
        self.messageIds.removeAll(where: { removed.contains($0) })
        // Removing a preview must never delete every revision of the source.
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
