import Foundation

@main
struct VGRAMSettingsSchemaTests {
    static func main() {
        let name = "test.vgram.schema." + UUID().uuidString
        let d = UserDefaults(suiteName: name)!
        defer { d.removePersistentDomain(forName: name) }
        let gone = "theme/0/checkmark.circle.fill"
        let keep = ["list/hub/ghost", "list/hub/icons", "list/hub/themes", "telegram/future"]
        let embedded: [String: Any] = [
            "vg.material": "vgram.material.crystal", "vg.quartz": true, "vg.quartz.power": 0.5,
            "vadogram.quickPins": [gone, "theme/0/vg.quartz", "theme/0/vg.quartz.power", "theme/0/neon"] + keep,
            "vadogram.quickPinLabels": [gone: ["Apply", "Themes"], keep[0]: ["Ghost", "VGRAM"]],
            "vadogram.gradientTheme": "ffaabbcc", "vg.quartz.custom": true, "future": "untouched"
        ]
        for (key, value) in embedded { d.set(value, forKey: key) }
        d.set(embedded, forKey: "vg.saved.43")
        d.set([embedded], forKey: "vg.undo")
        d.set(embedded, forKey: "vg.saved.unrelated")
        d.set(Data([1, 2, 3]), forKey: "unrelated.sentinel")

        VGRAMSettingsSchema.migrate(defaults: d)
        precondition(d.stringArray(forKey: "vadogram.quickPins") == keep)
        precondition(d.dictionary(forKey: "vadogram.quickPinLabels")?[gone] == nil)
        precondition(d.dictionary(forKey: "vadogram.quickPinLabels")?[keep[0]] != nil)
        precondition(d.data(forKey: "unrelated.sentinel") == Data([1, 2, 3]))
        precondition(d.string(forKey: "vadogram.gradientTheme") == "ffaabbcc")
        precondition(d.bool(forKey: "vg.quartz.custom"))
        for key in ["vg.material", "vg.quartz", "vg.quartz.power"] {
            precondition(d.object(forKey: key) == nil)
        }
        for snapshot in [d.dictionary(forKey: "vg.saved.43")!, (d.array(forKey: "vg.undo") as! [[String: Any]])[0], VGRAMSettingsSchema.cleanedSnapshot(embedded)] {
            precondition(snapshot["vg.material"] == nil)
            precondition(snapshot["future"] as? String == "untouched")
            precondition(snapshot["vadogram.quickPins"] as? [String] == keep)
        }
        precondition(d.dictionary(forKey: "vg.saved.unrelated")?["vg.material"] != nil)
        let after = d.persistentDomain(forName: name)!
        VGRAMSettingsSchema.migrate(defaults: d)
        precondition(NSDictionary(dictionary: after).isEqual(to: d.persistentDomain(forName: name)!))

        let schedule = VGRAMSettingsSchema.cleanedSnapshot([
            "vadogram.quickPins": ["theme/2/vg.start", "list/hub/ghost", "theme/2/vg.schedule", "theme/2/vg.end", "pin/ghost/schedule"],
            "vadogram.quickPinLabels": ["theme/2/vg.start": ["Start", "Studio"]],
            "vg.schedule": "on", "vg.start": 1380, "vg.end": 420, "vg.scheduleDays": [1, 2, 3]
        ])
        precondition(schedule["vadogram.quickPins"] as? [String] == ["pin/ghost/schedule", "list/hub/ghost"])
        let scheduleLabels = schedule["vadogram.quickPinLabels"] as? [String: Any]
        precondition(scheduleLabels?["pin/ghost/schedule"] as? [String] == ["Schedule", "Ghost Mode"])
        precondition(scheduleLabels?["theme/2/vg.start"] == nil)
        precondition(schedule["vg.schedule"] as? String == "on")
        precondition(schedule["vg.scheduleDays"] as? [Int] == [1, 2, 3])

        let newsSuite = "test.vgram.channel.migration." + UUID().uuidString
        let news = UserDefaults(suiteName: newsSuite)!
        defer { news.removePersistentDomain(forName: newsSuite) }
        news.set(1, forKey: "vg.settingsSchema.version")
        news.set(true, forKey: "vadogram.updateCheck")
        news.set(1.0, forKey: "vadogram.updateLastCheck")
        news.set(4099, forKey: "vadogram.updateLatestBuild")
        news.set("https://example.invalid/release", forKey: "vadogram.updateLatestURL")
        news.set("4099", forKey: "vadogram.whatsNew.lastBuild")
        news.set(Data([1, 2]), forKey: "vg.channelNews.cursor.42")
        news.set(true, forKey: "vg.channelNews.inviteShown.42")
        VGRAMSettingsSchema.migrate(defaults: news)
        precondition(news.bool(forKey: "vadogram.updateCheck"))
        precondition(news.object(forKey: "vadogram.updateLastCheck") == nil)
        precondition(news.object(forKey: "vadogram.updateLatestBuild") == nil)
        precondition(news.object(forKey: "vadogram.updateLatestURL") == nil)
        precondition(news.object(forKey: "vadogram.whatsNew.lastBuild") == nil)
        precondition(news.data(forKey: "vg.channelNews.cursor.42") == Data([1, 2]))
        precondition(news.bool(forKey: "vg.channelNews.inviteShown.42"))

        var fold = VGRAMFoldState(saved: ["group/chats", "group/look"])
        fold.reveal("group/chats")
        precondition(fold.hidden == ["group/look"] && fold.saved.contains("group/chats"))
        fold.toggle("group/links")
        precondition(fold.saved == ["group/chats", "group/look", "group/links"])
        fold.toggle("group/chats")
        precondition(fold.hidden.contains("group/chats"))
        fold.toggle("group/chats")
        d.set(fold.saved.sorted(), forKey: "vg.folds.list.v2.43.hub")
        let reopened = VGRAMFoldState(saved: Set(UserDefaults(suiteName: name)!.stringArray(forKey: "vg.folds.list.v2.43.hub")!))
        precondition(reopened.hidden == ["group/look", "group/links"])
        print("VGRAM: exact obsolete-key migration, retained favourites, profile/undo and fold persistence passed.")
    }
}
