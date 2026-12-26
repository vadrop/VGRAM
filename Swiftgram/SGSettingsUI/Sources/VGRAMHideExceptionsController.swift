import Display
import AccountContext
import SGSimpleSettings

/// The same small screen is reachable from Appearance and the existing owner's debug menu.
public func vgramHideExceptionsController(context: AccountContext) -> ViewController {
    return vadoGramListController(context: context, title: { lang in
        lang.hasPrefix("ru") ? "Исключения при скрытии мода" : "Mod visibility exceptions"
    }, sections: { lang in
        let ru = lang.hasPrefix("ru")
        return [
            VadoGramListSection(id: "visibilityExceptions", [
                .toggle(id: "music", title: ru ? "Вкладка «Музыка»" : "Music tab", value: VadoGramSettings.keepMusicTabWhenHidden),
                .toggle(id: "deleted", title: ru ? "Удалённые сообщения" : "Deleted messages", value: VadoGramSettings.keepDeletedMessagesWhenHidden),
                .toggle(id: "edited", title: ru ? "Индикаторы правок" : "Edit indicators", value: VadoGramSettings.keepEditIndicatorsWhenHidden),
                .footer(ru ? "Оставляет выбранное видимым, если оно уже включено в VGRAM. Не включает сами функции и не меняет сохранённые данные." : "Keeps selected items visible if they are already enabled in VGRAM. Does not enable the features themselves or change saved data.")
            ])
        ]
    }, tap: { _, _ in }, toggle: { id, value in
        switch id {
        case "music": VadoGramSettings.keepMusicTabWhenHidden = value
        case "deleted": VadoGramSettings.keepDeletedMessagesWhenHidden = value
        case "edited": VadoGramSettings.keepEditIndicatorsWhenHidden = value
        default: break
        }
    })
}
