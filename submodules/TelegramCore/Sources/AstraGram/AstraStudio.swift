import Foundation
import Postbox
import SwiftSignalKit

/// The promo studio (promo/studio): a debug build launched with --studio films the real app on a made-up, offline
/// account. No phone number, no server: the account and its chats are written straight into the local database, the
/// network only ever dials 127.0.0.1 and the account can never be logged out. Nobody's real data is involved.
public enum AstraStudio {
    /// Set by the app before any account starts (debug builds with --studio only).
    public static var isOffline = false
    /// Telegram's official language pack for the films (promo/studio/fetch_langpack.py), set by the app; the app cannot
    /// download it itself while offline.
    public static var localizationFile: String?

    static let selfId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(990_000_100))   // not one of user(1…99)
    static func user(_ n: Int64) -> PeerId { PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(990_000_000 + n)) }
}

/// "Logs in" an unauthorized account as the studio's made-up account and fills its chats.
public func astraStudioLogIn(accountManager: AccountManager<TelegramAccountManagerTypes>, account: UnauthorizedAccount) -> Signal<Void, NoError> {
    return account.postbox.transaction { transaction -> Void in
        // A fresh archive is initialized lazily on the first insert. Clear the seed hole
        // explicitly, otherwise every filter that includes it waits for an offline RPC.
        let initial = account.postbox.seedConfiguration.initializeChatListWithHole
        for (group, hole) in [(PeerGroupId.root, initial.topLevel), (Namespaces.PeerGroup.archive, initial.groups)] {
            if let hole {
                transaction.replaceChatListHole(groupId: group, index: hole.index, hole: nil)
            }
        }
        astraStudioFill(transaction: transaction, mediaBox: account.postbox.mediaBox)
        let state = AuthorizedAccountState(isTestingEnvironment: account.testingEnvironment, masterDatacenterId: account.masterDatacenterId, peerId: AstraStudio.selfId, state: nil, invalidatedChannels: [])
        initializedAppSettingsAfterLogin(transaction: transaction, appVersion: account.networkArguments.appVersion, syncContacts: false)
        transaction.setState(state)
    }
    |> mapToSignal { _ -> Signal<Void, NoError> in
        return accountManager.transaction { transaction -> Void in
            if let settings = astraStudioLocalization() {
                transaction.updateSharedData(SharedDataKeys.localizationSettings, { _ in PreferencesEntry(settings) })
            }
            switchToAuthorizedAccount(transaction: transaction, account: account, isSupportUser: false)
        }
    }
}

/// {code, version, strings: [{k, v} | {k, zero, one, two, few, many, other}]}
private func astraStudioLocalization() -> LocalizationSettings? {
    guard let path = AstraStudio.localizationFile, let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
          let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
          let code = json["code"] as? String, let strings = json["strings"] as? [[String: Any]] else {
        return nil
    }
    var entries: [LocalizationEntry] = []
    for s in strings {
        guard let key = s["k"] as? String else { continue }
        if let value = s["v"] as? String {
            entries.append(.string(key: key, value: value))
        } else if let other = s["other"] as? String {
            entries.append(.pluralizedString(key: key, zero: s["zero"] as? String, one: s["one"] as? String, two: s["two"] as? String, few: s["few"] as? String, many: s["many"] as? String, other: other))
        }
    }
    let version = (json["version"] as? NSNumber)?.int32Value ?? 1
    let name = code == "ru" ? "Русский" : code
    return LocalizationSettings(primaryComponent: LocalizationComponent(languageCode: code, localizedName: name, localization: Localization(version: version, entries: entries), customPluralizationCode: nil), secondaryComponent: nil)
}

private func astraStudioUser(_ id: PeerId, _ first: String, _ last: String? = nil, phone: String? = nil) -> TelegramUser {
    return TelegramUser(id: id, accessHash: nil, firstName: first, lastName: last, username: nil, phone: phone, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
}

private func astraStudioFill(transaction: Transaction, mediaBox: MediaBox) {
    let me = AstraStudio.selfId
    let anya = AstraStudio.user(1), misha = AstraStudio.user(2), lena = AstraStudio.user(3), papa = AstraStudio.user(4), katya = AstraStudio.user(5), dima = AstraStudio.user(6)
    let users = [astraStudioUser(me, "Алекс"), astraStudioUser(anya, "Аня"), astraStudioUser(misha, "Миша"), astraStudioUser(lena, "Лена"),
                 astraStudioUser(papa, "Папа"), astraStudioUser(katya, "Катя"), astraStudioUser(dima, "Дима")]
    updatePeersCustom(transaction: transaction, peers: users, update: { _, updated in updated })
    transaction.replaceContactPeerIds(Set([anya, misha, lena, papa, katya, dima]))
    // what a server would have sent with each profile: a private chat waits for it (its business intro) before showing
    transaction.updatePeerCachedData(peerIds: Set([me, anya, misha, lena, papa, katya, dima]), update: { _, _ in
        return CachedUserData().withUpdatedBusinessIntro(nil)
    })

    let now = Int32(Date().timeIntervalSince1970)
    // one chat: (author is me?, text, seconds ago, extra attributes)
    func chat(_ peer: PeerId, _ lines: [(Bool, String, Int32, [MessageAttribute])], unread: Int32, media: [Int: [Media]] = [:], protected: Set<Int> = []) {
        var stored: [StoreMessage] = []
        for (i, line) in lines.enumerated() {
            let id = MessageId(peerId: peer, namespace: Namespaces.Message.Cloud, id: Int32(i + 1))
            var flags: StoreMessageFlags = line.0 ? [] : [.Incoming]
            if protected.contains(i) { flags.insert(.CopyProtected) }
            var tags: MessageTags = []
            for case let file as TelegramMediaFile in media[i] ?? [] {
                tags.insert(file.isVideo ? .photoOrVideo : .file)
            }
            stored.append(StoreMessage(id: id, customStableId: nil, globallyUniqueId: nil, groupingKey: nil, threadId: nil, timestamp: now - line.2,
                                       flags: flags, tags: tags, globalTags: [], localTags: [], forwardInfo: nil,
                                       authorId: line.0 ? me : peer, text: line.1, attributes: line.3, media: media[i] ?? []))
        }
        let _ = transaction.addMessages(stored, location: .UpperHistoryBlock)
        // nothing to load from a server: the whole history is what is stored here
        transaction.removeHole(peerId: peer, threadId: nil, namespace: Namespaces.Message.Cloud, space: .everywhere, range: 1 ... Int32.max - 1)
        let last = Int32(lines.count)
        transaction.resetIncomingReadStates([peer: [Namespaces.Message.Cloud: .idBased(maxIncomingReadId: last - unread, maxOutgoingReadId: last, maxKnownId: last, count: unread, markedUnread: false)]])
        transaction.updatePeerChatListInclusion(peer, inclusion: .ifHasMessagesOrOneOf(groupId: .root, pinningIndex: nil, minTimestamp: nil))
    }
    if CommandLine.arguments.contains("--studio-features") {
        // Two different documents with the same name plus a protected copy for the export screen.
        var attachments: [Int: [Media]] = [:]
        for i in 0 ..< 3 {
            let resource = LocalFileMediaResource(fileId: Int64(992100 + i))
            let data = Data("Студия, документ \(i + 1)".utf8)
            mediaBox.storeResourceData(resource.id, data: data, synchronous: true)
            attachments[i] = [TelegramMediaFile(fileId: MediaId(namespace: Namespaces.Media.LocalFile, id: resource.fileId), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: "text/plain", size: Int64(data.count), attributes: [.FileName(fileName: "Программа.txt")], alternativeRepresentations: [])]
        }
        if let location = AstraStudio.localizationFile {
            let videoURL = URL(fileURLWithPath: location).deletingLastPathComponent().appendingPathComponent("studio-video.mp4")
            if let data = try? Data(contentsOf: videoURL, options: .mappedIfSafe), !data.isEmpty {
                let resource = LocalFileMediaResource(fileId: 992103)
                mediaBox.storeResourceData(resource.id, data: data, synchronous: true)
                attachments[3] = [TelegramMediaFile(fileId: MediaId(namespace: Namespaces.Media.LocalFile, id: resource.fileId), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: nil, mimeType: "video/mp4", size: Int64(data.count), attributes: [
                    .FileName(fileName: "Прогулка.mp4"),
                    .Video(duration: 4, size: PixelDimensions(width: 640, height: 360), flags: [], preloadSize: nil, coverTime: nil, videoCodec: nil)
                ], alternativeRepresentations: [])]
            }
        }
        let lines: [(Bool, String, Int32, [MessageAttribute])] = [
            (false, "", 96000, []), (false, "", 95400, []), (false, "", 94800, []),
            (false, "Беру билеты на пятницу", 93600, [])
        ]
        chat(dima, lines, unread: 0, media: attachments, protected: [2])
    } else {
        chat(dima, [(false, "Беру билеты на пятницу", 60 * 60 * 26, [])], unread: 0)
    }
    chat(papa, [(false, "Позвони, как сможешь", 60 * 60 * 20, [])], unread: 0)
    // a paid photo (Telegram Stars): only its tiny drawn preview is stored, as a server sends it before payment
    let lenaPaidPreview = Data([1,30,40,154,138,90,43,59,29,87,18,140,82,213,168,177,229,140,126,52,158,130,114,177,82,138,124,152,222,118,244,205,20,88,124,195,36,113,26,22,111,255,0,93,71,4,226,94,15,13,233,235,85,165,145,165,35,119,110,194,152,6,14,65,57,174,142,67,155,218,26,18,58,198,155,155,242,245,170,209,93,157,231,204,251,167,211,181,69,35,52,132,22,57,197,51,104,161,68,29,67,76,114,50,58,81,84,99,153,226,92,3,145,232,104,165,200,63,106,143])
    var gallery: [TelegramExtendedMedia] = [.preview(dimensions: PixelDimensions(width: 1280, height: 960), immediateThumbnailData: lenaPaidPreview, videoDuration: nil)]
    if CommandLine.arguments.contains("--studio-features") {
        gallery.append(.preview(dimensions: PixelDimensions(width: 960, height: 1280), immediateThumbnailData: lenaPaidPreview, videoDuration: 74))
    }
    let lenaPaid = TelegramMediaPaidContent(amount: 50, extendedMedia: gallery)
    chat(lena, [(true, "Во сколько встречаемся?", 60 * 60 * 6, []), (false, "Увидимся в галерее", 60 * 60 * 5, []), (false, "Угадай, где я", 60 * 25, [])], unread: 0, media: [2: [lenaPaid]])
    chat(katya, [(false, "Скинула конспект, глянь", 60 * 60 * 3, [])], unread: 1)
    chat(misha, [(false, "С днём рождения!", 60 * 40, [])], unread: 0)
    chat(anya, [
        (false, "Привет! Ты дома?", 60 * 9, []),
        (true, "Да, а что?", 60 * 8, []),
        (false, "Встретимся в 8?", 60 * 7, [AstraDeletedMessageAttribute(deletedAt: now - 60 * 6)]),
        (true, "А я уже прочитал", 60 * 5, []),
        (false, "Ладно, в 9", 60 * 3, [EditedMessageAttribute(date: now - 60 * 2, isHidden: false)])
    ], unread: 1)

    // Optional fixtures keep the default promo account unchanged. This branch is only reachable in
    // the offline studio, so tests can exercise chat activity, subscriptions and archive filtering.
    if CommandLine.arguments.contains("--studio-features") {
        transaction.updatePeerPresencesInternal(presences: [
            anya: TelegramUserPresence(status: .recently(isHidden: true), lastActivity: 0),
            misha: TelegramUserPresence(status: .recently(isHidden: true), lastActivity: 0),
            katya: TelegramUserPresence(status: .present(until: now - 60 * 15), lastActivity: 0)
        ], merge: { _, new in new })
        backfillChatActivity(transaction: transaction, accountPeerId: me, peerId: anya)

        func newsChannel(_ n: Int64, _ title: String, _ text: String, _ age: Int32, _ membership: TelegramChannelParticipationStatus, archive: Bool = false) {
            let id = PeerId(namespace: Namespaces.Peer.CloudChannel, id: PeerId.Id._internalFromInt64Value(990_000_000 + n))
            let channel = TelegramChannel(id: id, accessHash: nil, title: title, username: nil, photo: [], creationDate: 0, version: 0, participationStatus: membership, info: .broadcast(TelegramChannelBroadcastInfo(flags: [])), flags: [], restrictionInfo: nil, adminRights: nil, bannedRights: nil, defaultBannedRights: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, emojiStatus: nil, approximateBoostLevel: nil, subscriptionUntilDate: nil, verificationIconFileId: nil, sendPaidMessageStars: nil, linkedMonoforumId: nil)
            updatePeersCustom(transaction: transaction, peers: [channel], update: { _, updated in updated })
            chat(id, [(false, text, age, [])], unread: 0)
            if archive {
                transaction.updatePeerChatListInclusion(id, inclusion: .ifHasMessagesOrOneOf(groupId: Namespaces.PeerGroup.archive, pinningIndex: nil, minTimestamp: nil))
            }
        }
        newsChannel(21, "Город на плёнке", "В эту субботу встречаемся у старой водонапорной башни. Возьмите камеру и запасную плёнку.", 240, .member)
        newsChannel(22, "Книжная полка", "Клуб в четверг. Обсуждаем «Понедельник начинается в субботу». Начало в 19:00.", 4200, .member, archive: true)
        newsChannel(23, "Мастерская", "Выложили чертежи столика. Дубовая столешница, три ножки и ни одного шурупа.", 7400, .member)
        newsChannel(24, "Канал без подписки", "Этой записи не должно быть в новостях.", 1800, .left)
    }
    // folders like on a real phone
    let personal = ChatListFilterData(isShared: false, hasSharedLinks: false, categories: [], excludeMuted: false, excludeRead: false, excludeArchived: false,
                                      includePeers: ChatListFilterIncludePeers(peers: [anya, misha, lena, papa, dima], pinnedPeers: []), excludePeers: [], color: .violet)
    let work = ChatListFilterData(isShared: false, hasSharedLinks: false, categories: [], excludeMuted: false, excludeRead: false, excludeArchived: false,
                                  includePeers: ChatListFilterIncludePeers(peers: [katya], pinnedPeers: []), excludePeers: [], color: .blue)
    let _ = updateChatListFiltersState(transaction: transaction, { state in
        var state = state
        state.filters = [.allChats,
                         .filter(id: 2, title: ChatFolderTitle(text: "Личные", entities: [], enableAnimations: false), emoticon: nil, data: personal),
                         .filter(id: 3, title: ChatFolderTitle(text: "Работа", entities: [], enableAnimations: false), emoticon: nil, data: work)]
        state.remoteFilters = state.filters
        return state
    })
}
