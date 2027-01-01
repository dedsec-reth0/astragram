import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils
import AlertComponent

/// AstraGram: the settings and the own profile taken from one of the user's devices to another through a file in their
/// Saved Messages (`AstraDeviceTransfer`): the two rows beside the backup, and the offer to take a file that came from
/// another device.
public enum AstraDeviceTransferUI {
    /// A transfer file that was downloaded and read.
    private struct Received {
        let messageId: Int32
        let messageDate: Int32
        let object: [String: Any]
        let origin: AstraTransferOrigin
    }

    private enum Lookup {
        case missing
        /// There is one, but it could not be downloaded or is not AstraGram's.
        case failed
        case received(Received)
    }

    private static func strings(_ context: AccountContext) -> AstraStrings {
        return AstraStrings(context.sharedContext.currentPresentationData.with { $0 }.strings)
    }

    // MARK: This device

    /// A random ID, not the phone's own. It is kept with the vendor's ID, which is never sent: a new iPhone set up from
    /// this one's copy gets the settings too, but must not take this one's files for its own.
    private static var deviceId: String {
        let key = "astragram.transfer.device"
        let vendor = UIDevice.current.identifierForVendor?.uuidString ?? ""
        if let stored = UserDefaults.standard.dictionary(forKey: key) as? [String: String], let id = stored["id"], stored["vendor"] == vendor {
            return id
        }
        let id = UUID().uuidString.lowercased()
        UserDefaults.standard.set(["id": id, "vendor": vendor], forKey: key)
        return id
    }

    private static func checkedKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astragram.transfer.checked.\(accountPeerId.toInt64())"
    }

    /// The newest message whose file was offered already, or came from this device.
    private static func seenKey(_ accountPeerId: EnginePeer.Id) -> String {
        return "astragram.transfer.seen.\(accountPeerId.toInt64())"
    }

    private static func isSeen(_ messageId: Int32, accountPeerId: EnginePeer.Id) -> Bool {
        return Int32(clamping: UserDefaults.standard.integer(forKey: AstraDeviceTransferUI.seenKey(accountPeerId))) >= messageId
    }

    private static func noteSeen(_ messageId: Int32, accountPeerId: EnginePeer.Id) {
        if !AstraDeviceTransferUI.isSeen(messageId, accountPeerId: accountPeerId) {
            UserDefaults.standard.set(Int(messageId), forKey: AstraDeviceTransferUI.seenKey(accountPeerId))
        }
    }

    // MARK: Sending

    /// "Transfer to Another Device": says what goes and where, then sends the file.
    static func send(context: AccountContext) {
        let strings = AstraDeviceTransferUI.strings(context)
        astraConfirm(context: context, title: strings.transferSend, text: strings.transferSendText, action: strings.transferSendAction, isDestructive: false, confirmed: {
            let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
            |> deliverOnMainQueue).startStandalone(next: { peer in
                var look: [String: Any]?
                if case let .user(user)? = peer {
                    look = AstraLocalPremium.sharedLook(account: user)
                }
                AstraDeviceTransferUI.sendFile(context: context, look: look)
            })
        })
    }

    private static func sendFile(context: AccountContext, look: [String: Any]?) {
        let strings = AstraDeviceTransferUI.strings(context)
        let accountPeerId = context.account.peerId
        var object = AstraBackup.exportObject(isForTransfer: true)
        object["transfer"] = AstraDeviceTransfer.originObject(AstraTransferOrigin(device: AstraDeviceTransferUI.deviceId, platform: "ios", date: Int32(Date().timeIntervalSince1970)))
        object["account"] = AstraDeviceTransfer.accountObject(accountPeerId: accountPeerId, look: look, collections: AstraVisualGifts.collectionsToTransfer(accountPeerId: accountPeerId))
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys]) else {
            astraToast(context: context, strings.transferSendFailed)
            return
        }
        guard Int64(data.count) < AstraDeviceTransfer.maxFileSize else {
            astraToast(context: context, strings.transferTooLarge)
            return
        }
        let id = Int64.random(in: Int64.min ... Int64.max)
        let resource = LocalFileMediaResource(fileId: id, size: Int64(data.count), isSecretRelated: false)
        context.engine.resources.storeResourceData(id: EngineMediaResource.Id(resource.id), data: data, synchronous: true)
        let file = TelegramMediaFile(fileId: EngineMedia.Id(namespace: Namespaces.Media.LocalFile, id: id), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: "application/json", size: Int64(data.count), attributes: [.FileName(fileName: AstraDeviceTransfer.fileName)], alternativeRepresentations: [])
        let message: EnqueueMessage = .message(text: strings.transferCaption, attributes: [NotificationInfoMessageAttribute(flags: .muted)], inlineStickers: [:], mediaReference: .standalone(media: file), threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])
        let _ = (enqueueMessages(account: context.account, peerId: accountPeerId, messages: [message])
        |> take(1)
        |> deliverOnMainQueue).startStandalone(next: { ids in
            if ids.contains(where: { $0 != nil }) {
                AstraHaptics.success()
                astraToast(context: context, strings.transferSent)
            } else {
                astraToast(context: context, strings.transferSendFailed)
            }
        })
    }

    // MARK: Looking up

    /// The newest transfer file in the account's Saved Messages. A search that failed looks the same as an empty one.
    private static func newestMessage(context: AccountContext) -> Signal<EngineMessage?, NoError> {
        let accountPeerId = context.account.peerId
        return context.engine.messages.searchMessages(location: .peer(peerId: accountPeerId, fromId: nil, tags: .file, reactions: nil, threadId: nil, minDate: nil, maxDate: nil), query: AstraDeviceTransfer.fileName, state: nil, limit: 20)
        |> map { result, _ -> EngineMessage? in
            var newest: EngineMessage?
            for rawMessage in result.messages {
                let message = EngineMessage(rawMessage)
                guard AstraDeviceTransfer.file(in: message, accountPeerId: accountPeerId) != nil else {
                    continue
                }
                if let current = newest, current.id.id >= message.id.id {
                    continue
                }
                newest = message
            }
            return newest
        }
        |> take(1)
        |> timeout(30.0, queue: .mainQueue(), alternate: .single(nil))
        |> deliverOnMainQueue
    }

    private static func download(context: AccountContext, message: EngineMessage, file: TelegramMediaFile) -> Signal<Data?, NoError> {
        return Signal<Data?, NoError> { subscriber in
            let fetch = context.engine.resources.fetch(
                reference: FileMediaReference.message(message: MessageReference(message._asMessage()), media: file).abstract.resourceReference(file.resource),
                userLocation: .peer(message.id.peerId),
                userContentType: .file
            ).start(error: { _ in
                subscriber.putNext(nil)
                subscriber.putCompletion()
            })
            let data = (context.engine.resources.data(resource: EngineMediaResource(file.resource))
            |> filter { $0.isComplete }
            |> take(1)).start(next: { value in
                // The size told by the message may not be the file's.
                subscriber.putNext(value.availableSize < AstraDeviceTransfer.maxFileSize ? value.read() : nil)
                subscriber.putCompletion()
            })
            return ActionDisposable {
                fetch.dispose()
                data.dispose()
            }
        }
        |> take(1)
        |> timeout(60.0, queue: .mainQueue(), alternate: .single(nil))
        |> deliverOnMainQueue
    }

    private static func read(context: AccountContext, message: EngineMessage) -> Signal<Lookup, NoError> {
        guard let file = AstraDeviceTransfer.file(in: message, accountPeerId: context.account.peerId) else {
            return .single(.missing)
        }
        return AstraDeviceTransferUI.download(context: context, message: message, file: file)
        |> map { data -> Lookup in
            guard let data, let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], AstraBackup.isBackup(object), let origin = AstraDeviceTransfer.readOrigin(object["transfer"]) else {
                return .failed
            }
            return .received(Received(messageId: message.id.id, messageDate: message.timestamp, object: object, origin: origin))
        }
    }

    private static var isLookingUp = false

    /// "Get from Another Device".
    static func receive(context: AccountContext) {
        guard !AstraDeviceTransferUI.isLookingUp else {
            return
        }
        AstraDeviceTransferUI.isLookingUp = true
        let strings = AstraDeviceTransferUI.strings(context)
        astraToast(context: context, strings.transferLooking)
        let _ = (AstraDeviceTransferUI.newestMessage(context: context)
        |> mapToSignal { message -> Signal<Lookup, NoError> in
            guard let message else {
                return .single(.missing)
            }
            return AstraDeviceTransferUI.read(context: context, message: message)
        }
        |> deliverOnMainQueue).startStandalone(next: { result in
            AstraDeviceTransferUI.isLookingUp = false
            switch result {
            case .missing:
                astraToast(context: context, strings.transferNone)
            case .failed:
                astraToast(context: context, strings.transferFailed)
            case let .received(received):
                AstraDeviceTransferUI.noteSeen(received.messageId, accountPeerId: context.account.peerId)
                if received.origin.device == AstraDeviceTransferUI.deviceId {
                    astraToast(context: context, strings.transferOwn)
                } else {
                    AstraDeviceTransferUI.ask(context: context, received: received)
                }
            }
        })
    }

    // MARK: The offer

    /// Whether an alert may come by itself now: the app is open and nothing is over it.
    private static func canOffer(context: AccountContext) -> Bool {
        guard !context.account.testingEnvironment, !AstraStudio.isOffline, !AstraHiddenChats.isSecondPasscodeActive else {
            return false
        }
        guard UIApplication.shared.applicationState == .active, !AstraGate.isClosed, !AstraSecurityRuntime.isLocked else {
            return false
        }
        // The bot gate and the system's alerts are presented over the app's window.
        guard let mainWindow = context.sharedContext.mainWindow, let top = astraTopViewController(), top.presentingViewController == nil else {
            return false
        }
        var hasAlert = false
        mainWindow.forEachViewController({ controller in
            if controller is AlertScreen || controller is AlertController {
                hasAlert = true
            }
            return !hasAlert
        }, excludeNavigationSubControllers: true)
        return !hasAlert
    }

    /// Calls `f` when `canOffer` lets it, the passcode is not asked for and the account is the one on screen. Tried again
    /// for two minutes while the app is open: on a new device the bot gate comes first.
    private static func whenCanOffer(context: AccountContext, attemptsLeft: Int = 8, _ f: @escaping () -> Void) {
        let retry: () -> Void = {
            guard attemptsLeft > 0, UIApplication.shared.applicationState == .active else {
                return
            }
            Queue.mainQueue().after(15.0, {
                AstraDeviceTransferUI.whenCanOffer(context: context, attemptsLeft: attemptsLeft - 1, f)
            })
        }
        guard AstraDeviceTransferUI.canOffer(context: context) else {
            retry()
            return
        }
        let accountPeerId = context.account.peerId
        let _ = (combineLatest(
            context.sharedContext.appLockContext.isPasscodeLocked |> take(1),
            context.sharedContext.activeAccountContexts |> take(1)
        )
        |> deliverOnMainQueue).startStandalone(next: { isLocked, accounts in
            if !isLocked, accounts.primary?.account.peerId == accountPeerId, AstraDeviceTransferUI.canOffer(context: context) {
                f()
            } else {
                retry()
            }
        })
    }

    /// Looks for a file from another device, at most once an hour, and offers it once. Called a few seconds after the app
    /// opens.
    public static func offerIfNeeded(context: AccountContext) {
        AstraDeviceTransferUI.whenCanOffer(context: context, {
            let accountPeerId = context.account.peerId
            let now = Date().timeIntervalSince1970
            let checked = UserDefaults.standard.double(forKey: AstraDeviceTransferUI.checkedKey(accountPeerId))
            // A clock set back does not stop the check.
            if checked <= now && now - checked < 3600.0 {
                return
            }
            UserDefaults.standard.set(now, forKey: AstraDeviceTransferUI.checkedKey(accountPeerId))
            let _ = (AstraDeviceTransferUI.newestMessage(context: context)
            |> mapToSignal { message -> Signal<Lookup, NoError> in
                guard let message, !AstraDeviceTransferUI.isSeen(message.id.id, accountPeerId: accountPeerId) else {
                    return .single(.missing)
                }
                return AstraDeviceTransferUI.read(context: context, message: message)
            }
            |> deliverOnMainQueue).startStandalone(next: { result in
                guard case let .received(received) = result else {
                    return
                }
                if received.origin.device == AstraDeviceTransferUI.deviceId {
                    AstraDeviceTransferUI.noteSeen(received.messageId, accountPeerId: accountPeerId)
                    return
                }
                // Something else came up meanwhile: the file is offered another time.
                AstraDeviceTransferUI.whenCanOffer(context: context, {
                    if !AstraDeviceTransferUI.isSeen(received.messageId, accountPeerId: accountPeerId) {
                        AstraDeviceTransferUI.noteSeen(received.messageId, accountPeerId: accountPeerId)
                        AstraDeviceTransferUI.ask(context: context, received: received)
                    }
                })
            })
        })
    }

    private static func ask(context: AccountContext, received: Received) {
        let strings = AstraDeviceTransferUI.strings(context)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: strings.isRussian ? "ru_RU" : "en_US")
        formatter.dateFormat = strings.isRussian ? "d MMMM, HH:mm" : "MMMM d, h:mm a"
        let date = formatter.string(from: Date(timeIntervalSince1970: Double(received.origin.date ?? received.messageDate)))
        let device = received.origin.platform == "android" ? "Android" : "iPhone"
        let alert = textAlertController(context: context, title: strings.transferOfferTitle, text: strings.transferOfferText(device: device, date: date), actions: [
            TextAlertAction(type: .genericAction, title: strings.transferNotNow, action: {}),
            TextAlertAction(type: .defaultAction, title: strings.transferTake, action: {
                AstraDeviceTransferUI.apply(context: context, received: received)
            })
        ])
        context.sharedContext.mainWindow?.present(alert, on: .root, blockInteraction: false, completion: {})
    }

    // MARK: Taking

    private static func apply(context: AccountContext, received: Received) {
        let strings = AstraDeviceTransferUI.strings(context)
        let accountPeerId = context.account.peerId
        guard AstraBackup.importObject(received.object) else {
            astraToast(context: context, strings.transferFailed)
            return
        }
        let finish: () -> Void = {
            AstraHaptics.success()
            astraToast(context: context, strings.transferDone)
        }
        guard let account = AstraDeviceTransfer.readAccount(received.object["account"], accountPeerId: accountPeerId, now: Int32(Date().timeIntervalSince1970)) else {
            finish()
            return
        }
        AstraDeviceTransfer.replaceValues(with: account, accountPeerId: accountPeerId)
        if let collections = account.collections {
            AstraVisualGifts.replaceCollections(collections, accountPeerId: accountPeerId)
        }
        let _ = (AstraDeviceTransfer.replaceLook(with: account, account: context.account)
        |> take(1)
        |> deliverOnMainQueue).startStandalone(next: { _ in
            // As after an edit by hand; the look goes with the list of gifts.
            AstraVisualGifts.sendRating(context: context)
            AstraVisualGifts.sendProfile(context: context)
            AstraVisualGifts.refresh(context: context, sendMine: false, completion: { _ in })
            // Somebody may have taken a free username since the file was made.
            astraRecheckVisualUsernames(context: context)
            finish()
        })
    }
}
