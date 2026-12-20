import Foundation
import TelegramCore
import AccountContext
import UndoUI
import SGStrings
import AyuGramVoiceEffects

extension ChatControllerImpl {
    private func ayuVoiceRawResourceId(_ resource: LocalFileMediaResource) -> EngineMediaResource.Id {
        return EngineMediaResource.Id(LocalFileMediaResource(fileId: AyuGramVoiceEffects.rawFileId(for: resource.fileId)).id)
    }

    func ayuVoiceStoreRaw(processed: Data, resource: LocalFileMediaResource) {
        guard let raw = AyuGramVoiceEffects.rawData(forProcessed: processed) else {
            return
        }
        self.context.engine.resources.storeResourceData(id: self.ayuVoiceRawResourceId(resource), data: raw)
    }

    func ayuVoiceHasRaw(_ resource: LocalFileMediaResource) -> Bool {
        return self.context.engine.resources.completedResourcePath(id: self.ayuVoiceRawResourceId(resource)) != nil
    }

    func ayuVoiceSourcePath(_ resource: LocalFileMediaResource) -> String? {
        if let path = self.context.engine.resources.completedResourcePath(id: self.ayuVoiceRawResourceId(resource)) {
            return path
        }
        return self.context.engine.resources.completedResourcePath(id: EngineMediaResource.Id(resource.id))
    }

    func ayuPresentVoiceEffectsNotice(processed: Data) {
        guard let notice = AyuGramVoiceEffects.takeNotice(forProcessed: processed) else {
            return
        }
        let locale = self.presentationData.strings.baseLanguageCode
        let text: String
        switch notice {
        case let .bleeped(count):
            text = i18n("Ayu.VoiceFx.Notice.Bleeped", locale, "\(count)")
        case .bleepUnavailable:
            text = i18n("Ayu.VoiceFx.Notice.NoOffline", locale)
        case .bleepNotAllowed:
            text = i18n("Ayu.VoiceFx.Notice.NotAllowed", locale)
        case .bleepFailed:
            text = i18n("Ayu.VoiceFx.Notice.Failed", locale)
        }
        self.present(UndoOverlayController(presentationData: self.presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, action: { _ in return false }), in: .current)
    }
}
