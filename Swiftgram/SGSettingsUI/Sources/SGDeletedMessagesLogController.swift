import AccountContext
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData

// Both the settings shortcut and legacy deep links use the same snapshot timeline.
public func sgDeletedMessagesLogController(context: AccountContext) -> ViewController {
    return vgActivityLogController(context: context)
}

func sgDeletedMessagesLogController(context: AccountContext, snapshotsOnly: Bool, focusedId: EngineMessage.Id? = nil) -> ViewController {
    if !snapshotsOnly && focusedId == nil { return vgActivityLogController(context: context) }
    let ru = context.sharedContext.currentPresentationData.with { $0.strings.baseLanguageCode.hasPrefix("ru") }
    return vgArchiveController(context: context, peerId: focusedId?.peerId, title: ru ? "Сохранённые копии" : "Saved copies", missingOnly: snapshotsOnly && focusedId == nil, focusedId: focusedId)
}
