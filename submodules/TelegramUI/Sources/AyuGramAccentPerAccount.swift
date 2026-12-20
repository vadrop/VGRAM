import Foundation
import SwiftSignalKit
import TelegramCore
import TelegramUIPreferences
import SGSimpleSettings

final class AyuGramAccentPerAccount {
    private let accountManager: AccountManager<TelegramAccountManagerTypes>
    private var disposable: Disposable?
    private var settingsObserver: NSObjectProtocol?
    private var currentAccountId: AccountRecordId?
    private var appliedAccountId: AccountRecordId?
    private var currentSettings: PresentationThemeSettings?

    init(sharedContext: SharedAccountContextImpl) {
        self.accountManager = sharedContext.accountManager
        let accountId = sharedContext.activeAccountContexts
        |> map { contexts -> AccountRecordId? in
            return contexts.primary?.account.id
        }
        |> distinctUntilChanged
        let themeSettings = sharedContext.accountManager.sharedData(keys: [ApplicationSpecificSharedDataKeys.presentationThemeSettings])
        |> map { sharedData -> PresentationThemeSettings in
            return sharedData.entries[ApplicationSpecificSharedDataKeys.presentationThemeSettings]?.get(PresentationThemeSettings.self) ?? PresentationThemeSettings.defaultSettings
        }
        self.disposable = (combineLatest(queue: Queue.mainQueue(), accountId, themeSettings)
        |> deliverOnMainQueue).startStrict(next: { [weak self] accountId, settings in
            self?.update(accountId: accountId, settings: settings)
        })
        self.settingsObserver = NotificationCenter.default.addObserver(forName: AyuGramSettings.didChange, object: nil, queue: .main, using: { [weak self] _ in
            guard let self, let settings = self.currentSettings else {
                return
            }
            self.update(accountId: self.currentAccountId, settings: settings)
        })
    }

    deinit {
        self.disposable?.dispose()
        if let settingsObserver = self.settingsObserver {
            NotificationCenter.default.removeObserver(settingsObserver)
        }
    }

    private func update(accountId: AccountRecordId?, settings: PresentationThemeSettings) {
        self.currentAccountId = accountId
        self.currentSettings = settings
        guard AyuGramSettings.shared.extra.accentPerAccount, let accountId else {
            self.appliedAccountId = nil
            return
        }
        if self.appliedAccountId != accountId {
            self.appliedAccountId = accountId
            if let stored = AyuGramAccentPerAccount.load(accountId: accountId), stored != settings.themeSpecificAccentColors {
                let _ = updatePresentationThemeSettingsInteractively(accountManager: self.accountManager, { current in
                    return current.withUpdatedThemeSpecificAccentColors(stored)
                }).startStandalone()
                return
            }
        }
        AyuGramAccentPerAccount.store(settings.themeSpecificAccentColors, accountId: accountId)
    }

    private static func key(accountId: AccountRecordId) -> String {
        return "ayuGram.accentPerAccount.\(accountId.int64)"
    }

    private static func load(accountId: AccountRecordId) -> [Int64: PresentationThemeAccentColor]? {
        guard let raw = UserDefaults.standard.dictionary(forKey: AyuGramAccentPerAccount.key(accountId: accountId)) as? [String: Data] else {
            return nil
        }
        var result: [Int64: PresentationThemeAccentColor] = [:]
        for (key, data) in raw {
            guard let themeId = Int64(key) else {
                continue
            }
            result[themeId] = PresentationThemeAccentColor(decoder: EnginePostboxDecoder(buffer: EngineMemoryBuffer(data: data)))
        }
        return result
    }

    private static func store(_ colors: [Int64: PresentationThemeAccentColor], accountId: AccountRecordId) {
        var raw: [String: Data] = [:]
        for (themeId, color) in colors {
            raw["\(themeId)"] = EnginePostboxEncoder().encodeObjectToRawData(color).data
        }
        let key = AyuGramAccentPerAccount.key(accountId: accountId)
        if let current = UserDefaults.standard.dictionary(forKey: key) as? [String: Data], current == raw {
            return
        }
        UserDefaults.standard.set(raw, forKey: key)
    }
}
