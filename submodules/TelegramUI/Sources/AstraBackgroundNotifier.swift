import Foundation
import UIKit
import BackgroundTasks
import UserNotifications
import Intents
import SwiftSignalKit
import Postbox
import TelegramCore
import AccountContext
import TelegramPresentationData
import TelegramStringFormatting
import ConvertOpusToAAC

/// AstraGram: notifications without push.
///
/// A sideloaded Telegram gets no push notifications: Telegram's servers push only to the official app (its signing
/// certificate and API ID). Instead, AstraGram
/// * posts a local notification for every new message that arrives while the app is in the background (right after it
///   is closed, and whenever iOS keeps it running), and
/// * asks iOS to wake it up from time to time (background app refresh), connects for a short time, and the messages
///   that arrive are notified the same way.
/// iOS decides when to wake the app up (typically every 15–60 minutes, rarely in Low Power Mode or after the app was
/// swiped away), so these notifications come late.
final class AstraBackgroundNotifier {
    private let application: UIApplication
    private let sharedContext: Signal<SharedApplicationContext, NoError>
    private let refreshTaskId: String
    private var messagesDisposable: Disposable?
    private var hiddenChatsDisposable: Disposable?
    // Keyed by account too: a channel or supergroup message has the same id on every account that is in it, and each
    // account notifies it on its own.
    private struct NotifiedKey: Hashable {
        let accountId: AccountRecordId
        let messageId: MessageId
    }
    private var notifiedIds = Set<NotifiedKey>()
    // A cached resource can emit next and completed back to back. Preserve that order
    // while moving file work off the main queue, or completion can drop the attachment.
    private let recordingQueue = Queue(name: "AstraRecordingPreview", qos: .utility)
    private var activePreviews = 0

    /// Created during app launch: background task handlers must be registered before launch ends.
    init(application: UIApplication, sharedContext: Signal<SharedApplicationContext, NoError>, baseAppBundleId: String) {
        self.application = application
        self.sharedContext = sharedContext
        // AltStore changes the bundle identifier when it signs the app, but not the permitted task identifiers in
        // Info.plist: the identifier is taken from there.
        let permittedTaskIds = Bundle.main.object(forInfoDictionaryKey: "BGTaskSchedulerPermittedIdentifiers") as? [String] ?? []
        self.refreshTaskId = permittedTaskIds.first(where: { $0.hasSuffix(".refresh") }) ?? "\(baseAppBundleId).refresh"

        // Hiding a chat also removes the banners that were delivered before it was hidden.
        self.hiddenChatsDisposable = AstraHiddenChats.changes.start(next: { ids in
            guard !ids.isEmpty else { return }
            let center = UNUserNotificationCenter.current()
            center.getDeliveredNotifications { notifications in
                let identifiers = notifications.compactMap { notification -> String? in
                    return Self.isOfHiddenChat(notification.request.content) ? notification.request.identifier : nil
                }
                if !identifiers.isEmpty {
                    center.removeDeliveredNotifications(withIdentifiers: identifiers)
                }
            }
        })

        // New messages of every logged-in account, notified while the app is not in the foreground.
        self.messagesDisposable = (sharedContext
        |> take(1)
        |> mapToSignal { sharedApplicationContext -> Signal<(primary: AccountContext?, accounts: [(AccountRecordId, AccountContext, Int32)], currentAuth: UnauthorizedAccount?), NoError> in
            return sharedApplicationContext.sharedContext.activeAccountContexts
        }
        |> mapToSignal { _, contexts, _ -> Signal<(AccountContext, [AstraLocalNotification], Bool), NoError> in
            let signals = contexts.map { _, context, _ -> Signal<(AccountContext, [AstraLocalNotification], Bool), NoError> in
                return context.account.stateManager.astraIncomingMessageIds
                |> deliverOnMainQueue
                |> filter { _ in
                    return application.applicationState == .background && AstraGramSettings.current.backgroundNotifications
                }
                // Queue each batch: a newer account event must not cancel an in-flight notification read.
                |> mapToQueue { ids in
                    return combineLatest(
                        context.account.stateManager.astraNotifications(ids: ids),
                        context.sharedContext.appLockContext.autolockDeadline |> take(1)
                    )
                }
                |> map { notifications, deadline in
                    return (context, notifications, deadline != nil)
                }
            }
            // Every account's messages, as they come.
            return Signal { subscriber in
                let disposables = DisposableSet()
                for signal in signals {
                    disposables.add(signal.start(next: { value in
                        subscriber.putNext(value)
                    }))
                }
                return disposables
            }
        }
        |> deliverOnMainQueue).start(next: { [weak self] context, notifications, hasPasscode in
            self?.notify(context: context, notifications: notifications, hasPasscode: hasPasscode)
        })

        if #available(iOS 13.0, *) {
            let _ = BGTaskScheduler.shared.register(forTaskWithIdentifier: self.refreshTaskId, using: DispatchQueue.main, launchHandler: { [weak self] task in
                self?.performRefresh(task: task)
            })
        }
        let _ = NotificationCenter.default.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main, using: { [weak self] _ in
            self?.scheduleRefresh()
            // AstraGram: voice messages, round videos and music stop when the app is minimized (Settings → AstraGram
            // → Chats).
            if AstraGramSettings.current.pauseMediaOnMinimize, let self {
                let _ = (self.sharedContext
                |> take(1)
                |> deliverOnMainQueue).startStandalone(next: { sharedApplicationContext in
                    sharedApplicationContext.sharedContext.mediaManager.playlistControl(.playback(.pause), type: nil)
                })
            }
        })
        if !AstraStudio.isOffline && !CommandLine.arguments.contains("--studio") {   // the promo studio films the app: no permission prompt over the frame
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .badge, .sound], completionHandler: { _, _ in })
        }
    }

    deinit {
        self.messagesDisposable?.dispose()
        self.hiddenChatsDisposable?.dispose()
    }

    private func notify(context: AccountContext, notifications: [AstraLocalNotification], hasPasscode: Bool) {
        // Only while in the background: "inactive" is also Control Center or a Face ID prompt over the open app.
        guard AstraGramSettings.current.backgroundNotifications, self.application.applicationState == .background else {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        for notification in notifications {
            let message = notification.message
            let key = NotifiedKey(accountId: context.account.id, messageId: message.id)
            if self.notifiedIds.contains(key) || !message.flags.contains(.Incoming) || AstraGramSettings.shouldHideMessage(message) || AstraHiddenChats.isHidden(message.id.peerId.toInt64(), accountPeerId: context.account.peerId.toInt64()) {
                continue
            }
            self.notifiedIds.insert(key)

            let content = UNMutableNotificationContent()
            let chatTitle = message.peers[message.id.peerId].flatMap { EnginePeer($0).displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) } ?? "AstraGram"
            let recording = message.media.compactMap { $0 as? TelegramMediaFile }.first { $0.isVoice || $0.isInstantVideo }
            var body = message.text
            if let recording {
                body = recording.isInstantVideo ? presentationData.strings.Message_VideoMessage : presentationData.strings.Message_Audio
                if let duration = recording.duration, duration > 0, duration < Double(Int32.max) {
                    body += " (" + stringForDuration(Int32(duration.rounded(.up))) + ")"
                }
                if !message.text.isEmpty {
                    body += " " + message.text
                }
            } else if body.isEmpty {
                body = descriptionStringForMessage(
                    contentSettings: context.currentContentSettings.with { $0 },
                    message: EngineMessage(message),
                    strings: presentationData.strings,
                    nameDisplayOrder: presentationData.nameDisplayOrder,
                    dateTimeFormat: presentationData.dateTimeFormat,
                    accountPeerId: context.account.peerId
                ).0.string
            }
            if body.isEmpty {
                body = AstraStringsCompat.isRussian(presentationData) ? "Медиа" : "Media"
            }
            if message.id.peerId.namespace != Namespaces.Peer.CloudUser, let author = message.author, author.id != message.id.peerId {
                body = EnginePeer(author).displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) + ": " + body
            }
            content.title = chatTitle
            if hasPasscode {
                // Not even who wrote: the chat list itself is behind the passcode.
                content.title = "AstraGram"
            }
            // A chat locked with Face ID, a secret chat, a passcode or previews turned off: no text in the notification.
            let hidePreview = hasPasscode || !notification.displayContents || AstraGramSettings.current.lockedChats.contains(message.id.peerId.toInt64()) || message.id.peerId.namespace == Namespaces.Peer.SecretChat
            if hidePreview {
                body = AstraStringsCompat.isRussian(presentationData) ? "Новое сообщение" : "New message"
            }
            content.body = body
            content.sound = notification.quiet ? nil : .default
            content.threadIdentifier = "\(message.id.peerId.toInt64())"
            var userInfo: [AnyHashable: Any] = [
                "accountId": context.account.id.int64,
                "accountPeerId": context.account.peerId.toInt64(),
                "peerId": message.id.peerId.toInt64(),
                "messageId.namespace": message.id.namespace,
                "messageId.id": message.id.id
            ]
            // A tap on a forum topic's message opens that topic: AppDelegate reads "threadId" as a forum topic id, so it
            // is set only in forums (in other chats a thread id is a comment or reply thread, not a topic).
            if let threadId = message.threadId, let channel = message.peers[message.id.peerId] as? TelegramChannel, channel.flags.contains(.isForum) {
                userInfo["threadId"] = threadId
            }
            content.userInfo = userInfo
            // The sender's photo instead of the app icon (iOS communication notifications), unless the notification
            // must not say who wrote.
            let shownContent = hidePreview ? content : AstraStringsCompat.withSender(content, context: context, message: message, chatTitle: chatTitle, body: body, presentationData: presentationData)
            // The identifier has Telegram's "m<peer>:<namespace>:<id>" form, so ClearNotificationsManager recognizes it and
            // takes the notification down when the chat is read; the account suffix keeps the accounts' notifications apart.
            let identifier = "m\(message.id.peerId.toInt64()):\(message.id.namespace):\(message.id.id)_astra\(context.account.id.int64)"
            if !hidePreview, let recording, message.allowsAstraMediaExport,
               !message.attributes.contains(where: { $0 is MediaSpoilerMessageAttribute }),
               let size = recording.size, size > 0, size <= (recording.isVoice ? 5 : 20) * 1024 * 1024, self.activePreviews < 3 {
                self.postRecording(context: context, message: message, file: recording, identifier: identifier, content: shownContent)
            } else {
                Self.post(identifier: identifier, content: shownContent)
            }
        }
        if self.notifiedIds.count > 2000 {
            self.notifiedIds.removeAll()
        }
    }

    /// Whether the notification's chat is hidden in the account it came to; a chat hidden in one account may be shown in
    /// another. A notification without its account (an older build's) goes by the active one.
    private static func isOfHiddenChat(_ content: UNNotificationContent) -> Bool {
        guard let peerId = content.userInfo["peerId"] as? NSNumber else {
            return false
        }
        if let accountPeerId = content.userInfo["accountPeerId"] as? NSNumber {
            return AstraHiddenChats.isHidden(peerId.int64Value, accountPeerId: accountPeerId.int64Value)
        }
        return AstraHiddenChats.isHidden(peerId.int64Value)
    }

    private static func post(identifier: String, content: UNMutableNotificationContent, tempFile: TempBoxFile? = nil) {
        let request = UNNotificationRequest(identifier: identifier, content: content, trigger: nil)
        UNUserNotificationCenter.current().add(request) { error in
            if let tempFile {
                TempBox.shared.dispose(tempFile)
            }
            if Self.isOfHiddenChat(content) {
                UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
                return
            }
            // iOS can reject an attachment even after the initializer accepted its type.
            if error != nil && !content.attachments.isEmpty {
                content.attachments = []
                Self.post(identifier: identifier, content: content)
            }
        }
    }

    /// Sideloaded builds can lack NotificationContent. Let iOS play the attachment in the expanded banner.
    /// Use a disposable copy because the notification center moves files into its own storage.
    private func postRecording(context: AccountContext, message: Message, file: TelegramMediaFile, identifier: String, content: UNMutableNotificationContent) {
        self.activePreviews += 1
        let resources = context.engine.resources
        let reference = AnyMediaReference.message(message: MessageReference(message), media: file)
        let tempFile = TempBox.shared.tempFile(fileName: file.isInstantVideo ? "video.mp4" : "voice.m4a")
        let fetch = resources.fetch(
            reference: reference.resourceReference(file.resource),
            userLocation: .peer(message.id.peerId),
            userContentType: file.isInstantVideo ? .video : .audio,
            reportResultStatus: true
        )
        let attachment = fetch
        |> deliverOn(self.recordingQueue)
        |> mapToSignal { _ -> Signal<String?, FetchResourceError> in
            guard let source = resources.completedResourcePath(id: EngineMediaResource.Id(file.resource.id)) else {
                return .single(nil)
            }
            if file.isInstantVideo {
                do {
                    try FileManager.default.copyItem(atPath: source, toPath: tempFile.path)
                    return .single(tempFile.path)
                } catch {
                    return .single(nil)
                }
            }
            return convertOpusToAAC(sourcePath: source, allocateTempFile: { tempFile.path })
            |> castError(FetchResourceError.self)
        }
        |> map { path -> UNNotificationAttachment? in
            guard let path else { return nil }
            return try? UNNotificationAttachment(identifier: "recording", url: URL(fileURLWithPath: path), options: nil)
        }
        |> `catch` { _ -> Signal<UNNotificationAttachment?, NoError> in .single(nil) }
        // A fetch can also finish without any data. Always produce one notification,
        // falling back to the recording's label when preparation fails or times out.
        |> then(.single(nil))
        |> timeout(5.0, queue: .mainQueue(), alternate: .single(nil))
        |> take(1)
        |> mapToSignal { preview in
            // A recording may finish downloading after the chat was read, deleted or muted.
            return context.account.stateManager.astraNotifications(ids: [message.id])
            |> map { (preview, $0.first) }
        }
        |> deliverOnMainQueue
        let _ = attachment.startStandalone(next: { [weak self] preview, current in
            self?.activePreviews -= 1
            guard let current, self?.application.applicationState == .background, AstraGramSettings.current.backgroundNotifications,
                  !AstraHiddenChats.isHidden(message.id.peerId.toInt64(), accountPeerId: context.account.peerId.toInt64()), !AstraGramSettings.current.lockedChats.contains(message.id.peerId.toInt64()) else {
                TempBox.shared.dispose(tempFile)
                return
            }
            content.sound = current.quiet ? nil : .default
            if !current.displayContents {
                content.body = AstraStringsCompat.isRussian(context.sharedContext.currentPresentationData.with { $0 }) ? "Новое сообщение" : "New message"
            } else if let preview, current.message.allowsAstraMediaExport,
                      !current.message.attributes.contains(where: { $0 is MediaSpoilerMessageAttribute }),
                      current.message.media.contains(where: { ($0 as? TelegramMediaFile)?.resource.id == file.resource.id }) {
                content.attachments = [preview]
            }
            Self.post(identifier: identifier, content: content, tempFile: tempFile)
        })
    }

    private func scheduleRefresh() {
        guard #available(iOS 13.0, *), AstraGramSettings.current.backgroundNotifications else {
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: self.refreshTaskId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15.0 * 60.0)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch let error {
            // NSLog, not Logger.shared: this also runs when the app goes to the background before launch has set
            // up the shared logger (for example on the API ID screen), where Logger.shared asserts.
            NSLog("[AstraGram] Could not schedule background refresh: \(error)")
        }
    }

    @available(iOS 13.0, *)
    private func performRefresh(task: BGTask) {
        // The next wakeup is requested first, so it is not lost if this one runs out of time.
        self.scheduleRefresh()

        // Connect for a short time: the messages that arrive are notified by the subscription above.
        let disposable = (self.sharedContext
        |> take(1)
        |> mapToSignal { sharedApplicationContext -> Signal<(SharedApplicationContext, [Account]), NoError> in
            return sharedApplicationContext.sharedContext.activeAccountContexts
            |> take(1)
            |> map { _, contexts, _ -> (SharedApplicationContext, [Account]) in
                return (sharedApplicationContext, contexts.map { $0.1.account })
            }
        }
        |> deliverOnMainQueue).start(next: { sharedApplicationContext, accounts in
            sharedApplicationContext.wakeupManager.allowBackgroundTimeExtension(timeout: 25.0, extendNow: true)
            for account in accounts {
                sharedApplicationContext.notificationManager.beginPollingState(account: account)
            }
        })
        var completed = false
        let complete: (Bool) -> Void = { success in
            if !completed {
                completed = true
                disposable.dispose()
                task.setTaskCompleted(success: success)
            }
        }
        // The expiration handler is not called on the main queue; `complete` belongs to it.
        task.expirationHandler = {
            Queue.mainQueue().async {
                complete(false)
            }
        }
        Queue.mainQueue().after(25.0, {
            complete(true)
        })
    }
}

private enum AstraStringsCompat {  // also holds the notification sender helpers
    static func isRussian(_ presentationData: PresentationData) -> Bool {
        let code = presentationData.strings.baseLanguageCode.lowercased()
        return code.hasPrefix("ru") || code.hasPrefix("uk") || code.hasPrefix("be")
    }

    /// iOS 15 communication notification: the author's photo (or iOS's initials) in place of the app icon, which stays
    /// as a small badge. Needs the communication-notifications entitlement, which a re-signing tool may drop; then iOS
    /// throws and the notification stays as it was.
    static func withSender(_ content: UNMutableNotificationContent, context: AccountContext, message: Message, chatTitle: String, body: String, presentationData: PresentationData) -> UNMutableNotificationContent {
        guard #available(iOS 15.0, *) else {
            return content
        }
        let chatPeer = message.peers[message.id.peerId]
        let isPrivate = message.id.peerId.namespace == Namespaces.Peer.CloudUser
        let isChannel = (chatPeer as? TelegramChannel).flatMap { channel -> Bool in
            if case .broadcast = channel.info { return true }
            return false
        } ?? false
        // A channel post speaks as the channel; in groups the author, in private chats the other person.
        guard let senderPeer = (isPrivate || isChannel) ? chatPeer : (message.author ?? chatPeer) else {
            return content
        }
        let senderName = EnginePeer(senderPeer).displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
        var nameComponents = PersonNameComponents()
        nameComponents.nickname = senderName
        let image = Self.avatarImage(peer: senderPeer, resources: context.engine.resources)
        let sender = INPerson(
            personHandle: INPersonHandle(value: "\(senderPeer.id.toInt64())", type: .unknown),
            nameComponents: nameComponents,
            displayName: senderName,
            image: image,
            contactIdentifier: nil,
            customIdentifier: "\(senderPeer.id.toInt64())",
            isMe: false,
            suggestionType: .none
        )
        let me = INPerson(personHandle: INPersonHandle(value: "0", type: .unknown), nameComponents: nil, displayName: nil, image: nil, contactIdentifier: nil, customIdentifier: nil, isMe: true, suggestionType: .none)
        let isGroup = !isPrivate && !isChannel
        let intent = INSendMessageIntent(
            recipients: isGroup ? [me, sender] : [me],
            outgoingMessageType: .outgoingMessageText,
            content: body,
            speakableGroupName: isGroup ? INSpeakableString(spokenPhrase: chatTitle) : nil,
            conversationIdentifier: "\(message.id.peerId.toInt64())",
            serviceName: nil,
            sender: sender,
            attachments: nil
        )
        if let image {
            intent.setImage(image, forParameterNamed: \.sender)
        }
        let interaction = INInteraction(intent: intent, response: nil)
        interaction.direction = .incoming
        interaction.donate(completion: nil)
        guard let updated = try? content.updating(from: intent), let mutable = updated.mutableCopy() as? UNMutableNotificationContent else {
            return content
        }
        return mutable
    }

    /// The peer's small profile photo when it is already downloaded, cut into a circle; nil lets iOS draw initials.
    static func avatarImage(peer: Peer, resources: TelegramEngine.Resources) -> INImage? {
        guard let resource = smallestImageRepresentation(peer.profileImageRepresentations)?.resource,
              let path = resources.completedResourcePath(id: EngineMediaResource.Id(resource.id)),
              let source = UIImage(contentsOfFile: path) else {
            return nil
        }
        let size = CGSize(width: 96.0, height: 96.0)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        let rounded = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            UIBezierPath(ovalIn: CGRect(origin: .zero, size: size)).addClip()
            source.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let data = rounded.pngData() else {
            return nil
        }
        return INImage(imageData: data)
    }
}
