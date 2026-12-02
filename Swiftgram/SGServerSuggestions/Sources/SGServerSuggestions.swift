import SGSimpleSettings

import Foundation
import Postbox
import SwiftSignalKit

private var sgDismissedSuggestionsPromise = ValuePromise<Set<String>>(Set())
private var sgDismissedSuggestions: Set<String> = Set() {
    didSet {
        sgDismissedSuggestionsPromise.set(sgDismissedSuggestions)
    }
}

public func dismissSGProvidedSuggestion(suggestionId: String) {
    sgDismissedSuggestions.insert(suggestionId)
    SGSimpleSettings.shared.dismissedSGSuggestions.append(suggestionId)
}

public func getSGProvidedSuggestions(account: Account) -> Signal<Data?, NoError> {
    let key: PostboxViewKey = .preferences(keys: Set([PreferencesKeys.appConfiguration]))

    vgCheckForUpdate()
    return combineLatest(account.postbox.combinedView(keys: [key]), sgDismissedSuggestionsPromise.get(), vgUpdateSuggestionPromise.get())
    |> map { views, dismissedSuggestionsValue, vgUpdateSuggestion -> Data? in
        guard let view = views.views[key] as? PreferencesView,
              let appConfiguration = view.values[PreferencesKeys.appConfiguration]?.get(AppConfiguration.self) else {
            return nil
        }

        func parseAnnouncements(from string: String?) -> [[String: Any]] {
            guard let string = string,
                  let data = string.data(using: .utf8),
                  let json = try? JSONSerialization.jsonObject(with: data, options: []),
                  let array = json as? [[String: Any]] else {
                return []
            }
            return array
        }

        let ghSuggestions = parseAnnouncements(from: appConfiguration.sgGHSettings.announcementsData)
        let webSuggestions = parseAnnouncements(from: appConfiguration.sgWebSettings.global.announcementsData)
        // MARK: VGram — a newer VGram release goes first
        let combinedSuggestions = (vgUpdateSuggestion.map { [$0] } ?? []) + ghSuggestions + webSuggestions
        let filteredSuggestions = combinedSuggestions.filter { suggestion in
            guard let id = suggestion["id"] as? String else {
                return true
            }
            return !dismissedSuggestionsValue.contains(id)
                && !SGSimpleSettings.shared.dismissedSGSuggestions.contains(id)
        }

        guard let modifiedData = try? JSONSerialization.data(withJSONObject: filteredSuggestions, options: []) else {
            return nil
        }
        return modifiedData
    }
    |> distinctUntilChanged
}

// MARK: VGram — update notice. At most every few hours VGram asks GitHub (anonymous GET, nothing about the user is sent)
// for the latest release of the public vadrop/VGRAM repository. If its build number is higher than the installed one,
// a notice "A new version of VGram is available" sits at the top of the chat list; a tap opens that release's page.
// Can be turned off in VGram settings ("vadogram.updateCheck").
public let vgUpdateSuggestionIdPrefix = "vgram-update-"
private let vgUpdateSuggestionPromise = Promise<[String: Any]?>([String: Any]?.none)
private var vgUpdateCheckStarted = false

private func vgInstalledBuild() -> Int {
    let value = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
    return Int(value) ?? 0
}

private func vgMakeUpdateSuggestion(build: Int, url: String) -> [String: Any]? {
    guard (UserDefaults.standard.object(forKey: "vadogram.updateCheck") as? Bool) ?? true else {
        return nil
    }
    guard build > vgInstalledBuild(), url.hasPrefix("https://github.com/vadrop/VGRAM/releases/") else {
        return nil
    }
    let isRussian = Locale.preferredLanguages.first?.hasPrefix("ru") ?? false
    return [
        "id": vgUpdateSuggestionIdPrefix + "\(build)",
        "type": "SG_URL",
        "title": isRussian ? "Доступна новая версия VGRAM" : "A new version of VGRAM is available",
        "text": isRussian ? "Сборка \(build). Нажми, чтобы открыть релиз." : "Build \(build). Tap to open the release.",
        "url": url,
        "need_auth": false,
        "permanent": true
    ]
}

public func vgRefreshUpdateSuggestion() {
    let build = UserDefaults.standard.integer(forKey: "vadogram.updateLatestBuild")
    let url = UserDefaults.standard.string(forKey: "vadogram.updateLatestURL") ?? ""
    vgUpdateSuggestionPromise.set(.single(vgMakeUpdateSuggestion(build: build, url: url)))
}

private func vgCheckForUpdate() {
    if vgUpdateCheckStarted {
        return
    }
    vgUpdateCheckStarted = true
    // Show what the last check found straight away.
    vgRefreshUpdateSuggestion()
    guard (UserDefaults.standard.object(forKey: "vadogram.updateCheck") as? Bool) ?? true else {
        return
    }
    let now = Date().timeIntervalSince1970
    let lastCheck = UserDefaults.standard.double(forKey: "vadogram.updateLastCheck")
    if now - lastCheck < 4.0 * 60.0 * 60.0 {
        return
    }
    guard let requestURL = URL(string: "https://api.github.com/repos/vadrop/VGRAM/releases/latest") else {
        return
    }
    var request = URLRequest(url: requestURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20.0)
    request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
    URLSession.shared.dataTask(with: request, completionHandler: { data, response, _ in
        guard let data, let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            return
        }
        guard let json = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any], let tag = json["tag_name"] as? String, let htmlURL = json["html_url"] as? String else {
            return
        }
        // Tags look like vgram-<version>-<build>.
        guard let buildString = tag.split(separator: "-").last, let build = Int(buildString) else {
            return
        }
        DispatchQueue.main.async {
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "vadogram.updateLastCheck")
            UserDefaults.standard.set(build, forKey: "vadogram.updateLatestBuild")
            UserDefaults.standard.set(htmlURL, forKey: "vadogram.updateLatestURL")
            vgRefreshUpdateSuggestion()
        }
    }).resume()
}
