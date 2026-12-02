import SGStrings
import AccountContext
import Display
import Foundation
import ItemListUI
import PresentationDataUtils
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AVFoundation
import UIKit
import UndoUI

// MARK: VGram — the list of recorded calls (files in Documents/VGram/CallRecordings, written by TelegramCallsUI).
// A tap: listen or share, send to Saved Messages, or delete. Nothing leaves the phone unless you send it.
private let vgCallRecordingChangedName = Notification.Name("vadogram.callRecordingChanged")

private struct VGCallRecordingFile: Equatable {
    let url: URL
    let date: Date
    let size: Int64
    let duration: Double
}

private func vgCallRecordingsDirectory() -> URL {
    let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    return documents.appendingPathComponent("VGram", isDirectory: true).appendingPathComponent("CallRecordings", isDirectory: true)
}

private func vgCallRecordingFiles() -> [VGCallRecordingFile] {
    let directory = vgCallRecordingsDirectory()
    let urls = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey], options: [.skipsHiddenFiles])) ?? []
    var result: [VGCallRecordingFile] = []
    for url in urls where ["m4a", "mp4"].contains(url.pathExtension.lowercased()) {
        let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey])
        let duration = CMTimeGetSeconds(AVURLAsset(url: url).duration)
        result.append(VGCallRecordingFile(url: url, date: values?.contentModificationDate ?? Date(), size: Int64(values?.fileSize ?? 0), duration: duration.isFinite ? duration : 0.0))
    }
    return result.sorted(by: { $0.date > $1.date })
}

private final class VGCallRecordingsArguments {
    let open: (URL) -> Void

    init(open: @escaping (URL) -> Void) {
        self.open = open
    }
}

private enum VGCallRecordingsEntry: ItemListNodeEntry {
    case info(String)
    case row(index: Int, url: URL, label: String, text: String)

    var section: ItemListSectionId {
        switch self {
        case .info:
            return 0
        case .row:
            return 1
        }
    }

    var stableId: Int {
        switch self {
        case .info:
            return Int.min
        case let .row(index, _, _, _):
            return index
        }
    }

    static func <(lhs: VGCallRecordingsEntry, rhs: VGCallRecordingsEntry) -> Bool {
        switch (lhs, rhs) {
        case (.info, _):
            return true
        case (.row, .info):
            return false
        case let (.row(l, _, _, _), .row(r, _, _, _)):
            return l < r
        }
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! VGCallRecordingsArguments
        switch self {
        case let .info(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .row(_, url, label, text):
            return ItemListTextWithLabelItem(presentationData: presentationData, label: label, text: text, style: .blocks, enabledEntityTypes: [], multiline: true, sectionId: self.section, action: {
                arguments.open(url)
            })
        }
    }
}

private func vgDurationString(_ seconds: Double) -> String {
    let total = Int(seconds.rounded())
    let h = total / 3600
    let m = (total % 3600) / 60
    let s = total % 60
    if h > 0 {
        return String(format: "%d:%02d:%02d", h, m, s)
    }
    return String(format: "%d:%02d", m, s)
}

public func vgCallRecordingsController(context: AccountContext) -> ViewController {
    var presentControllerImpl: ((ViewController) -> Void)?
    var presentNativeImpl: ((UIViewController) -> Void)?
    let refreshPromise = ValuePromise<Int>(0, ignoreRepeated: false)
    var refreshCounter = 0
    let refresh = {
        refreshCounter += 1
        refreshPromise.set(refreshCounter)
    }

    let arguments = VGCallRecordingsArguments(open: { url in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let lang = presentationData.strings.baseLanguageCode
        let actionSheet = ActionSheetController(presentationData: presentationData)
        actionSheet.setItemGroups([
            ActionSheetItemGroup(items: [
                ActionSheetTextItem(title: url.deletingPathExtension().lastPathComponent),
                ActionSheetButtonItem(title: i18n("VGram.CallRec.Share", lang), action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    presentNativeImpl?(UIActivityViewController(activityItems: [url], applicationActivities: nil))
                }),
                ActionSheetButtonItem(title: i18n("VGram.CallRec.ToSaved", lang), action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    let size = Int64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                    let duration = CMTimeGetSeconds(AVURLAsset(url: url).duration)
                    let resource = LocalFileReferenceMediaResource(localFilePath: url.path, randomId: Int64.random(in: Int64.min ... Int64.max))
                    let isVideo = url.pathExtension.lowercased() == "mp4"
                    let fileAttributes: [TelegramMediaFileAttribute]
                    if isVideo {
                        // Video calls are written at 720×1280 (VGramCallRecording.swift).
                        fileAttributes = [.Video(duration: duration.isFinite ? duration : 0.0, size: PixelDimensions(width: 720, height: 1280), flags: [.supportsStreaming], preloadSize: nil, coverTime: nil, videoCodec: nil), .FileName(fileName: url.lastPathComponent)]
                    } else {
                        fileAttributes = [.Audio(isVoice: false, duration: Int(duration.isFinite ? duration : 0.0), title: url.deletingPathExtension().lastPathComponent, performer: "VGRAM", waveform: nil), .FileName(fileName: url.lastPathComponent)]
                    }
                    let file = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: isVideo ? "video/mp4" : "audio/mp4", size: size, attributes: fileAttributes, alternativeRepresentations: [])
                    let _ = context.engine.messages.enqueueOutgoingMessage(to: context.account.peerId, replyTo: nil, content: .file(.standalone(media: file))).start()
                    let text = i18n("VGram.CallRec.Sent", lang)
                    presentControllerImpl?(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: 2.0, customUndoText: nil), elevatedLayout: false, action: { _ in return false }))
                }),
                ActionSheetButtonItem(title: presentationData.strings.Common_Delete, color: .destructive, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                    try? FileManager.default.removeItem(at: url)
                    refresh()
                })
            ]),
            ActionSheetItemGroup(items: [
                ActionSheetButtonItem(title: presentationData.strings.Common_Cancel, action: { [weak actionSheet] in
                    actionSheet?.dismissAnimated()
                })
            ])
        ])
        presentControllerImpl?(actionSheet)
    })

    let changes = Signal<Int, NoError> { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: vgCallRecordingChangedName, object: nil, queue: .main, using: { _ in
            subscriber.putNext(0)
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    let filesSignal = combineLatest(changes, refreshPromise.get())
    |> map { _, _ -> [VGCallRecordingFile] in
        return vgCallRecordingFiles()
    }

    let signal = combineLatest(queue: Queue.mainQueue(), context.sharedContext.presentationData, filesSignal)
    |> map { presentationData, files -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let presentationData = vadoGramMonochrome(presentationData)
        let lang = presentationData.strings.baseLanguageCode
        let dateFormatter = DateFormatter()
        dateFormatter.dateStyle = .short
        dateFormatter.timeStyle = .short
        var entries: [VGCallRecordingsEntry] = []
        let totalSize = files.reduce(Int64(0), { $0 + $1.size })
        if files.isEmpty {
            entries.append(.info(i18n("VGram.CallRec.Empty", lang)))
        } else {
            entries.append(.info(i18n("VGram.CallRec.Hint", lang) + " " + ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file)))
        }
        for (index, file) in files.enumerated() {
            let name = file.url.deletingPathExtension().lastPathComponent
            let title = name.count > 20 ? String(name.dropFirst(20)) : name
            let kind = file.url.pathExtension.lowercased() == "mp4" ? (lang == "ru" ? "Видео · " : "Video · ") : ""
            let label = kind + dateFormatter.string(from: file.date) + " · " + vgDurationString(file.duration) + " · " + ByteCountFormatter.string(fromByteCount: file.size, countStyle: .file)
            entries.append(.row(index: index, url: file.url, label: label, text: title.isEmpty ? name : title))
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(i18n("VGram.CallRec.List", lang)), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    presentControllerImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root), with: nil)
    }
    presentNativeImpl = { [weak controller] c in
        if let popover = c.popoverPresentationController, let view = controller?.view {
            popover.sourceView = view
            popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1.0, height: 1.0)
        }
        controller?.view.window?.rootViewController?.present(c, animated: true)
    }
    return controller
}
