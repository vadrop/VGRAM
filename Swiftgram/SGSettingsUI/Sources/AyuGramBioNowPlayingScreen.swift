import Foundation
import UIKit
import MediaPlayer
import Display
import SwiftSignalKit
import AccountContext
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import ItemListUI
import TextFormat
import SGSimpleSettings
import SGStrings

private enum AyuBioNowPlayingSection: Int32 {
    case main
    case template
    case preview
    case timeout
}

private enum AyuBioNowPlayingEntry: ItemListNodeEntry, Equatable {
    case toggle(title: String, value: Bool)
    case appleMusic(title: String)
    case mainInfo(text: String)
    case templateHeader(text: String)
    case template(text: String, placeholder: String)
    case resetTemplate(title: String)
    case templateInfo(text: String)
    case previewHeader(text: String)
    case previewPlaying(label: String, text: String)
    case previewLong(label: String, text: String)
    case previewIdle(label: String, text: String)
    case previewInfo(text: String)
    case timeoutHeader(text: String)
    case timeout(title: String, label: String)
    case timeoutInfo(text: String)

    var section: ItemListSectionId {
        switch self {
        case .toggle, .appleMusic, .mainInfo:
            return AyuBioNowPlayingSection.main.rawValue
        case .templateHeader, .template, .resetTemplate, .templateInfo:
            return AyuBioNowPlayingSection.template.rawValue
        case .previewHeader, .previewPlaying, .previewLong, .previewIdle, .previewInfo:
            return AyuBioNowPlayingSection.preview.rawValue
        case .timeoutHeader, .timeout, .timeoutInfo:
            return AyuBioNowPlayingSection.timeout.rawValue
        }
    }

    var stableId: Int {
        switch self {
        case .toggle:
            return 0
        case .appleMusic:
            return 1
        case .mainInfo:
            return 2
        case .templateHeader:
            return 10
        case .template:
            return 11
        case .resetTemplate:
            return 12
        case .templateInfo:
            return 13
        case .previewHeader:
            return 20
        case .previewPlaying:
            return 21
        case .previewLong:
            return 22
        case .previewIdle:
            return 23
        case .previewInfo:
            return 24
        case .timeoutHeader:
            return 30
        case .timeout:
            return 31
        case .timeoutInfo:
            return 32
        }
    }

    static func < (lhs: AyuBioNowPlayingEntry, rhs: AyuBioNowPlayingEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! AyuBioNowPlayingArguments
        switch self {
        case let .appleMusic(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: arguments.appleMusic)
        case let .toggle(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("music.note.list", color: AyuGramRowColor.pink), title: title, value: value, maximumNumberOfLines: 0, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(value)
            })
        case let .mainInfo(text), let .templateInfo(text), let .previewInfo(text), let .timeoutInfo(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .templateHeader(text), let .previewHeader(text), let .timeoutHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .template(text, placeholder):
            return ItemListMultilineInputItem(presentationData: presentationData, systemStyle: .glass, text: text, placeholder: placeholder, maxLength: ItemListMultilineInputItemTextLimit(value: 140, display: false), sectionId: self.section, style: .blocks, capitalization: false, autocorrection: false, textUpdated: { value in
                arguments.updateTemplate(value)
            })
        case let .resetTemplate(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.resetTemplate()
            })
        case let .previewPlaying(label, text), let .previewLong(label, text), let .previewIdle(label, text):
            return ItemListTextWithLabelItem(presentationData: presentationData, label: label, text: text, style: .blocks, enabledEntityTypes: [], multiline: true, sectionId: self.section, action: nil)
        case let .timeout(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: ayuGramRowIcon("timer", color: AyuGramRowColor.orange), title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.chooseTimeout()
            })
        }
    }
}

private final class AyuBioNowPlayingArguments {
    let toggle: (Bool) -> Void
    var appleMusic: () -> Void = {}
    let updateTemplate: (String) -> Void
    let resetTemplate: () -> Void
    let chooseTimeout: () -> Void

    init(toggle: @escaping (Bool) -> Void, updateTemplate: @escaping (String) -> Void, resetTemplate: @escaping () -> Void, chooseTimeout: @escaping () -> Void) {
        self.toggle = toggle
        self.updateTemplate = updateTemplate
        self.resetTemplate = resetTemplate
        self.chooseTimeout = chooseTimeout
    }
}

private func ayuBioTimeoutLabel(_ minutes: Int32, locale: String) -> String {
    if minutes <= 0 {
        return i18n("Ayu.BioNowPlaying.TimeoutOff", locale)
    }
    return i18n("Ayu.BioNowPlaying.TimeoutMinutes", locale, "\(minutes)")
}

private func ayuBioNotificationSignal(_ name: Notification.Name, accountId: Int64) -> Signal<Void, NoError> {
    return Signal { subscriber in
        subscriber.putNext(Void())
        let observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: { notification in
            if let changed = notification.userInfo?["accountId"] as? Int64, changed != accountId {
                return
            }
            subscriber.putNext(Void())
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

public func ayuGramBioNowPlayingController(context: AccountContext, favoriteFocus: String? = nil) -> ViewController {
    let favorites = VGFavoriteList(favoriteFocus)
    let accountId = context.account.peerId.id._internalGetInt64Value()
    let peerId = context.account.peerId
    let store = AyuGramBioNowPlayingStore.shared
    var presentControllerImpl: ((ViewController) -> Void)?

    let arguments = AyuBioNowPlayingArguments(toggle: { value in
        store.update(accountId: accountId) { config in
            config.enabled = value
        }
    }, updateTemplate: { value in
        store.update(accountId: accountId) { config in
            config.template = value
        }
    }, resetTemplate: {
        store.update(accountId: accountId) { config in
            config.template = AyuGramBioNowPlayingConfig.defaultTemplate
        }
    }, chooseTimeout: {
        let data = context.sharedContext.currentPresentationData.with { $0 }
        let locale = data.strings.baseLanguageCode
        let current = store.config(accountId: accountId).timeoutMinutes
        let sheet = ActionSheetController(presentationData: data)
        var items: [ActionSheetItem] = []
        for minutes in AyuGramBioNowPlayingConfig.timeoutChoices {
            items.append(ActionSheetButtonItem(title: (minutes == current ? "✓ " : "") + ayuBioTimeoutLabel(minutes, locale: locale), color: .accent, action: { [weak sheet] in
                sheet?.dismissAnimated()
                store.update(accountId: accountId) { config in
                    config.timeoutMinutes = minutes
                }
            }))
        }
        sheet.setItemGroups([
            ActionSheetItemGroup(items: items),
            ActionSheetItemGroup(items: [ActionSheetButtonItem(title: data.strings.Common_Cancel, color: .accent, action: { [weak sheet] in sheet?.dismissAnimated() })])
        ])
        presentControllerImpl?(sheet)
    })

    arguments.appleMusic = {
        if store.config(accountId: accountId).appleMusic {
            store.update(accountId: accountId) { $0.appleMusic = false }
            return
        }
        MPMediaLibrary.requestAuthorization { status in
            DispatchQueue.main.async {
                if status == .authorized {
                    store.update(accountId: accountId) { $0.appleMusic = true }
                } else {
                    let strings = context.sharedContext.currentPresentationData.with { $0 }.strings
                    let ru = strings.baseLanguageCode.hasPrefix("ru")
                    presentControllerImpl?(textAlertController(context: context, title: "Apple Music", text: ru ? "Разреши VGRAM доступ к медиатеке в настройках iPhone." : "Allow media library access for VGRAM in Settings.", actions: [
                        TextAlertAction(type: .defaultAction, title: strings.Common_OK, action: {})
                    ]))
                }
            }
        }
    }

    let aboutSignal: Signal<String?, NoError> = context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.AboutText(id: peerId))
    |> map { value -> String? in
        switch value {
        case let .known(text):
            return text ?? ""
        case .unknown:
            return nil
        }
    }
    let limitSignal: Signal<Int, NoError> = context.engine.data.subscribe(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
    |> mapToSignal { peer -> Signal<Int, NoError> in
        return context.engine.data.subscribe(TelegramEngine.EngineData.Item.Configuration.UserLimits(isPremium: peer?.isPremium ?? false))
        |> map { limits -> Int in
            return max(1, Int(limits.maxAboutLength))
        }
    }
    let _ = context.engine.peers.fetchAndUpdateCachedPeerData(peerId: peerId).startStandalone()

    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, aboutSignal, limitSignal, ayuBioNotificationSignal(AyuGramBioNowPlayingStore.didChange, accountId: accountId), ayuBioNotificationSignal(AyuGramBioNowPlayingStore.trackDidChange, accountId: accountId))
    |> map { presentationData, about, limit, _, _ -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let locale = presentationData.strings.baseLanguageCode
        func s(_ key: String) -> String {
            return i18n(key, locale)
        }
        let config = store.config(accountId: accountId)
        let template = config.effectiveTemplate
        let original = config.originalBio ?? about ?? ""
        let current = store.currentTrack(accountId: accountId)
        let sample = current ?? AyuGramBioNowPlayingTrack(title: "Blinding Lights", artist: "The Weeknd")
        let playing = AyuGramBioNowPlayingRender.render(template: template, track: sample, limit: limit)
        let longTrack = AyuGramBioNowPlayingTrack(title: "Never Gonna Give You Up (Extended Club Mix) [2024 Remaster]", artist: "Rick Astley & The Stock Aitken Waterman Orchestra")
        let long = AyuGramBioNowPlayingRender.render(template: template, track: longTrack, limit: limit)
        func counter(_ text: String) -> String {
            return " · \(AyuGramBioNowPlayingRender.length(text))/\(limit)"
        }

        var entries: [AyuBioNowPlayingEntry] = []
        entries.append(.toggle(title: s("Ayu.BioNowPlaying.Toggle"), value: config.enabled))
        if config.enabled {
            let ru = locale.hasPrefix("ru")
            entries.append(.appleMusic(title: config.appleMusic ? (ru ? "Отключить Apple Music" : "Disconnect Apple Music") : (ru ? "Подключить Apple Music" : "Connect Apple Music")))
        }
        entries.append(.mainInfo(text: s("Ayu.BioNowPlaying.Info")))
        entries.append(.templateHeader(text: s("Ayu.BioNowPlaying.TemplateSection")))
        entries.append(.template(text: config.template, placeholder: AyuGramBioNowPlayingConfig.defaultTemplate))
        if config.template != AyuGramBioNowPlayingConfig.defaultTemplate {
            entries.append(.resetTemplate(title: s("Ayu.BioNowPlaying.ResetTemplate")))
        }
        entries.append(.templateInfo(text: i18n("Ayu.BioNowPlaying.TemplateInfo", locale, "\(limit)")))
        entries.append(.previewHeader(text: s("Ayu.BioNowPlaying.PreviewSection")))
        entries.append(.previewPlaying(label: s(current == nil ? "Ayu.BioNowPlaying.PreviewSample" : "Ayu.BioNowPlaying.PreviewNow") + counter(playing), text: playing))
        entries.append(.previewLong(label: s("Ayu.BioNowPlaying.PreviewLong") + counter(long), text: long))
        entries.append(.previewIdle(label: s("Ayu.BioNowPlaying.PreviewIdle") + counter(original), text: original.isEmpty ? s("Ayu.BioNowPlaying.PreviewEmpty") : original))
        entries.append(.previewInfo(text: s("Ayu.BioNowPlaying.PreviewInfo")))
        entries.append(.timeoutHeader(text: s("Ayu.BioNowPlaying.TimeoutSection")))
        entries.append(.timeout(title: s("Ayu.BioNowPlaying.Timeout"), label: ayuBioTimeoutLabel(config.timeoutMinutes, locale: locale)))
        entries.append(.timeoutInfo(text: s("Ayu.BioNowPlaying.TimeoutInfo")))

        let favoriteLocale = presentationData.strings.baseLanguageCode
        let favoriteSection = i18n("Ayu.BioNowPlaying.Title", favoriteLocale)
        let scroll = favorites.update(entries.map { entry -> VGFavorite? in
            guard let title = entry.favoriteTitle(favoriteLocale) else { return nil }
            return VGFavorite("detail/bio/" + String(entry.stableId), title, favoriteSection)
        })
        let state = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(s("Ayu.BioNowPlaying.Title")), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        return (state, (ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, initialScrollToItem: scroll), arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    favorites.install(on: controller, context: context)
    presentControllerImpl = { [weak controller] value in
        controller?.present(value, in: .window(.root))
    }
    return controller
}

private extension AyuBioNowPlayingEntry {
    func favoriteTitle(_ locale: String) -> String? {
        switch self {
        case let .toggle(t, _), let .resetTemplate(t), let .timeout(t, _): return t
        case .appleMusic: return "Apple Music"
        case .template: return i18n("Ayu.BioNowPlaying.TemplateSection", locale)
        default: return nil
        }
    }
}
